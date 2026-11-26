import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:postgres/postgres.dart' as pg;

import '../../core/exceptions.dart';
import '../../core/neon.dart';
import '../../core/utils.dart';
import '../local/entities.dart';
import '../models.dart';
import '../repository/online_repos.dart';

typedef Cmd = Map<String, dynamic>;

/// Rejoue sur Neon une commande de l'outbox.
///  - Créations : INSERT avec l'uuid du téléphone, ON CONFLICT DO NOTHING (rejouable sans doublon).
///  - Décisions : mêmes règles et même audit que les repositories Neon, après conversion uuid → id.
///    Si la ligne est déjà dans l'état voulu (confirmation perdue lors d'un envoi précédent), on ne fait rien.
/// Toute GestionException (sauf ErrConnexion) = refus définitif du serveur → commande mise de côté.
class RemoteExecutor {
  static Future<void> executer(OutboxEntity op) async {
    final x = jsonDecode(op.payload) as Cmd;
    switch (op.operation) {
      case 'PRODUIT_CREER': return _produitCreer(x);
      case 'PRODUIT_MODIFIER': return _produitModifier(x);
      case 'PRODUIT_ACTIF': return _produitActif(x);
      case 'PRODUIT_SEUIL': return _produitSeuil(x);
      case 'PRODUIT_VALIDER': return _produitDecision(x, 'valide');
      case 'PRODUIT_REFUSER': return _produitDecision(x, 'refuse');
      case 'NUMERO_AJOUTER': return _numeroAjouter(x);
      case 'NUMERO_SUPPRIMER': return _numeroSupprimer(x);
      case 'COMMANDE_CREER': return _commandeCreer(x);
      case 'COMMANDE_ANNULER': return _commandeAnnuler(x);
      case 'PAIEMENT_CREER': return _paiementCreer(x);
      case 'PAIEMENT_VALIDER': return _paiementValider(x);
      case 'PAIEMENT_REJETER': return _paiementRejeter(x);
      case 'PAIEMENT_REMETTRE': return _paiementRemettre(x);
      case 'MESSAGE_ENREGISTRER': return _messageEnregistrer(x);
      case 'MESSAGE_ANOMALIE': return _messageAnomalie(x);
      case 'MOUVEMENT_DEMANDER': return _mouvementDemander(x);
      case 'MOUVEMENT_VALIDER': return _mouvementValider(x);
      case 'MOUVEMENT_REFUSER': return _mouvementRefuser(x);
      case 'SORTIE_ENREGISTRER': return _sortieEnregistrer(x);
      case 'SORTIE_VALIDER': return _sortieValider(x);
      case 'SORTIE_REFUSER': return _sortieRefuser(x);
      default: throw ErrValidation('Opération inconnue : ${op.operation}');
    }
  }

  // ---------- Outils ----------

  static DateTime _date(Object? ms) => DateTime.fromMillisecondsSinceEpoch(asInt(ms), isUtc: true);

  /// Date au format texte pour `?::timestamptz`.
  static String _ts(Object? ms) => _date(ms).toIso8601String();

  static Future<int> _idDe(pg.Session s, String table, String uuid) async {
    final r = await s.queryOne('SELECT id FROM $table WHERE uuid = ?::uuid', [uuid]);
    if (r == null) {
      throw ErrNonTrouve("Introuvable sur le serveur ($table, uuid $uuid) : l'opération qui la crée n'est peut-être pas passée.");
    }
    return asInt(r['id']);
  }

  /// Convertit les uuid en id et lit l'état courant de la ligne (colonne ou expression [etatSql]).
  static Future<_Ctx> _ctx(String table, String uuid, String acteurUuid,
      {String etatSql = 'statut', String? messageUuid}) =>
      Neon.read((c) async => _Ctx(
            id: await _idDe(c, table, uuid),
            acteur: await _idDe(c, 'utilisateurs', acteurUuid),
            etat: (await c.queryOne('SELECT ($etatSql)::text AS v FROM $table WHERE uuid = ?::uuid', [uuid]))?['v'] as String?,
            extra: messageUuid == null ? null : await _idDe(c, 'messages_transfert', messageUuid),
          ));

  // ---------- Produits ----------

  /// Le serveur ne fait pas confiance au téléphone : seul un gérant / boss peut créer un produit déjà confirmé.
  static Future<bool> _estConfirmateur(pg.Session c, int acteurId) async {
    final r = (await c.queryOne('SELECT role::text AS role FROM utilisateurs WHERE id = ?', [acteurId]))?['role'];
    return r == DbRole.gerant.db || r == DbRole.admin.db;
  }

  static Future<void> _produitCreer(Cmd x) => Neon.transaction((c) async {
        final acteur = await _idDe(c, 'utilisateurs', x['acteurUuid']);
        final statut = await _estConfirmateur(c, acteur) ? (x['statut'] ?? 'valide') : 'en_attente';
        final seuil = x['seuil'] ?? seuilAlerteDefaut;
        final r = await c.queryOne(
          'INSERT INTO produits (uuid, nom, prix, quantite_stock, code_barre, seuil_alerte, statut_validation) '
          'VALUES (?::uuid,?,?::numeric,?,?,?,?) ON CONFLICT (uuid) DO NOTHING RETURNING id',
          [x['uuid'], x['nom'], x['prix'], x['stock'], x['codeBarre'], seuil, statut],
        );
        if (r != null) {
          await auditer(c, 'produits', asInt(r['id']), ActionAudit.insert, null,
              jsonOf({
                'nom': x['nom'], 'prix': x['prix'], 'quantite_stock': x['stock'], 'code_barre': x['codeBarre'],
                'seuil_alerte': seuil, 'statut_validation': statut,
              }), acteur);
        }
      });

  static Future<void> _produitSeuil(Cmd x) => Neon.transaction((c) async {
        final acteur = await _idDe(c, 'utilisateurs', x['acteurUuid']);
        final id = await _idDe(c, 'produits', x['uuid']);
        await c.run('UPDATE produits SET seuil_alerte = ? WHERE id = ?', [x['seuil'], id]);
        await auditer(c, 'produits', id, ActionAudit.update, null, jsonOf({'seuil_alerte': x['seuil']}), acteur);
      });

  /// Confirme ou refuse un produit en attente (rejouable : déjà dans l'état voulu = rien à faire).
  static Future<void> _produitDecision(Cmd x, String statut) => Neon.transaction((c) async {
        final acteur = await _idDe(c, 'utilisateurs', x['acteurUuid']);
        if (!await _estConfirmateur(c, acteur)) {
          throw const ErrEtatInvalide('Seul le gérant ou le boss peut confirmer les produits');
        }
        final id = await _idDe(c, 'produits', x['uuid']);
        final avant = (await c.queryOne('SELECT statut_validation::text AS v FROM produits WHERE id = ? FOR UPDATE', [id]))!['v'] as String;
        if (avant != statut) {
          if (avant != 'en_attente') throw ErrEtatInvalide('Produit déjà traité ($avant)');
          await c.run('UPDATE produits SET statut_validation = ? WHERE id = ?', [statut, id]);
          await auditer(c, 'produits', id, ActionAudit.update, jsonOf({'statut_validation': avant}),
              jsonOf({'statut_validation': statut}), acteur);
        }
      });

  static Future<void> _produitModifier(Cmd x) async {
    final (id, acteur) = await Neon.read((c) async =>
        (await _idDe(c, 'produits', x['uuid']), await _idDe(c, 'utilisateurs', x['acteurUuid'])));
    await ProduitRepository().modifier(id, x['nom'], Decimal.parse(x['prix']), x['codeBarre'], acteur);
  }

  static Future<void> _produitActif(Cmd x) async {
    final (id, acteur) = await Neon.read((c) async =>
        (await _idDe(c, 'produits', x['uuid']), await _idDe(c, 'utilisateurs', x['acteurUuid'])));
    await ProduitRepository().definirActif(id, x['actif'] == true, acteur);
  }

  static Future<void> _numeroAjouter(Cmd x) => Neon.transaction((c) async {
        await c.run('INSERT INTO numeros_reception (uuid, operateur, numero) VALUES (?::uuid,?,?) ON CONFLICT DO NOTHING',
            [x['uuid'], x['operateur'], x['numero']]);
      });

  static Future<void> _numeroSupprimer(Cmd x) => Neon.transaction((c) async {
        await c.run('DELETE FROM numeros_reception WHERE uuid = ?::uuid', [x['uuid']]);
      });

  // ---------- Commandes ----------

  static Future<void> _commandeCreer(Cmd x) => Neon.transaction((c) async {
        final serveur = await _idDe(c, 'utilisateurs', x['serveurUuid']);
        final r = await c.queryOne(
          'INSERT INTO commandes (uuid, date_commande, serveur_id) VALUES (?::uuid,?::timestamptz,?) ON CONFLICT (uuid) DO NOTHING RETURNING id',
          [x['uuid'], _ts(x['dateCommande']), serveur],
        );
        if (r == null) return; // déjà appliquée lors d'un envoi précédent
        final id = asInt(r['id']);
        final lignes = [...(x['lignes'] as List)]
          ..sort((a, b) => (a['produitUuid'] as String).compareTo(b['produitUuid'] as String));
        for (final l in lignes) {
          final p = await c.queryOne(
                  'SELECT id, nom, quantite_stock FROM produits WHERE uuid = ?::uuid FOR UPDATE', [l['produitUuid']]) ??
              (throw ErrNonTrouve('Produit introuvable sur le serveur (uuid ${l['produitUuid']})'));
          final stock = asInt(p['quantite_stock']);
          final quantite = asInt(l['quantite']);
          if (stock < quantite) {
            throw ErrStockInsuffisant("Stock serveur insuffisant pour « ${p['nom']} » (disponible : $stock, vendu : $quantite)");
          }
          await c.run('UPDATE produits SET quantite_stock = quantite_stock - ? WHERE id = ?', [quantite, asInt(p['id'])]);
          await c.run(
              'INSERT INTO lignes_commande (commande_id, produit_id, quantite, prix_unitaire) VALUES (?,?,?,?::numeric)',
              [id, asInt(p['id']), quantite, l['prixUnitaire']]);
        }
        await auditer(c, 'commandes', id, ActionAudit.insert, null,
            jsonOf({'statut': 'en_attente', 'serveur_id': serveur, 'nb_lignes': lignes.length}), serveur);
      });

  static Future<void> _commandeAnnuler(Cmd x) async {
    final k = await _ctx('commandes', x['uuid'], x['acteurUuid']);
    if (k.etat == StatutCommande.annulee.db) return;
    await CommandeRepository().annuler(k.id, x['motif'] ?? '', k.acteur);
  }

  // ---------- Paiements ----------

  static Future<void> _paiementCreer(Cmd x) => Neon.transaction((c) async {
        if (await c.queryOne('SELECT 1 AS v FROM paiements WHERE uuid = ?::uuid', [x['uuid']]) != null) return;
        final cmdId = await _idDe(c, 'commandes', x['commandeUuid']);
        final statut = (await c.queryOne('SELECT statut::text AS v FROM commandes WHERE id = ? FOR UPDATE', [cmdId]))!['v'];
        if (statut != StatutCommande.enAttente.db) {
          throw ErrEtatInvalide("La commande n'accepte plus de paiement sur le serveur (statut : $statut)");
        }
        final acteur = await _idDe(c, 'utilisateurs', x['genereParUuid']);
        final r = await c.queryOne(
          'INSERT INTO paiements (uuid, type_paiement, montant, date_paiement, commande_id, genere_par, '
          'reference_transaction, numero_expediteur) VALUES (?::uuid,?,?::numeric,?::timestamptz,?,?,?,?) RETURNING id',
          [x['uuid'], x['type'], x['montant'], _ts(x['datePaiement']), cmdId, acteur, x['reference'], x['numeroExpediteur']],
        );
        await auditer(c, 'paiements', asInt(r!['id']), ActionAudit.insert, null,
            jsonOf({'type': x['type'], 'montant': x['montant'], 'commande_id': cmdId}), acteur);
      });

  static Future<void> _paiementValider(Cmd x) async {
    final k = await _ctx('paiements', x['uuid'], x['acteurUuid'], messageUuid: x['messageUuid']);
    if (k.etat == StatutPaiement.valide.db) return;
    await PaiementRepository().valider(k.id, k.acteur, k.extra);
  }

  static Future<void> _paiementRejeter(Cmd x) async {
    final k = await _ctx('paiements', x['uuid'], x['acteurUuid']);
    if (k.etat == StatutPaiement.rejete.db) return;
    await PaiementRepository().rejeter(k.id, k.acteur);
  }

  static Future<void> _paiementRemettre(Cmd x) async {
    final k = await _ctx('paiements', x['uuid'], x['acteurUuid'],
        etatSql: "CASE WHEN date_remise_caisse IS NULL THEN 'non' ELSE 'oui' END");
    if (k.etat == 'oui') return;
    await PaiementRepository().remettreEnCaisse(k.id, k.acteur);
  }

  // ---------- Messages de transfert ----------

  static Future<void> _messageEnregistrer(Cmd x) => Neon.transaction((c) async {
        final numeroId = await _idDe(c, 'numeros_reception', x['numeroReceptionUuid']);
        final notifieId = x['utilisateurNotifieUuid'] == null ? null : await _idDe(c, 'utilisateurs', x['utilisateurNotifieUuid']);
        await c.run(
          'INSERT INTO messages_transfert (uuid, operateur, montant, numero_expediteur, reference_transaction, '
          'date_reception, numero_reception_id, utilisateur_notifie_id) VALUES (?::uuid,?,?::numeric,?,?,?::timestamptz,?,?) ON CONFLICT DO NOTHING',
          [x['uuid'], x['operateur'], x['montant'], x['numeroExpediteur'], x['reference'], _ts(x['dateReception']), numeroId, notifieId],
        );
      });

  static Future<void> _messageAnomalie(Cmd x) async {
    final k = await _ctx('messages_transfert', x['uuid'], x['acteurUuid'], etatSql: 'statut_rapprochement');
    if (k.etat == StatutRapprochement.anomalie.db) return;
    await MessageTransfertRepository().signalerAnomalie(k.id, k.acteur);
  }

  // ---------- Mouvements de stock ----------

  static int _calculerStock(TypeMouvement type, int ancien, int quantite) {
    final nouveau = switch (type) {
      TypeMouvement.entree => ancien + quantite,
      TypeMouvement.sortie || TypeMouvement.perte => ancien - quantite,
      TypeMouvement.ajustement || TypeMouvement.inventaire => quantite,
    };
    if (nouveau < 0) throw ErrStockInsuffisant('Stock insuffisant (actuel : $ancien, retrait : $quantite)');
    return nouveau;
  }

  static Future<void> _mouvementDemander(Cmd x) => Neon.transaction((c) async {
        if (await c.queryOne('SELECT 1 AS v FROM mouvements_stock WHERE uuid = ?::uuid', [x['uuid']]) != null) return;
        final produitId = await _idDe(c, 'produits', x['produitUuid']);
        final acteur = await _idDe(c, 'utilisateurs', x['effectueParUuid']);
        final stock = asInt((await c.queryOne('SELECT quantite_stock FROM produits WHERE id = ?', [produitId]))!['quantite_stock']);
        final type = TypeMouvement.fromDb(x['type']);
        final quantite = asInt(x['quantite']);
        final r = await c.queryOne(
          'INSERT INTO mouvements_stock (uuid, type_action, quantite, ancienne_valeur, nouvelle_valeur, date_action, produit_id, effectue_par) '
          'VALUES (?::uuid,?,?,?,?,?::timestamptz,?,?) RETURNING id',
          [x['uuid'], x['type'], quantite, stock, _calculerStock(type, stock, quantite), _ts(x['dateAction']), produitId, acteur],
        );
        await auditer(c, 'mouvements_stock', asInt(r!['id']), ActionAudit.insert, null,
            jsonOf({'type': x['type'], 'quantite': quantite, 'produit_id': produitId}), acteur);
      });

  static Future<void> _mouvementValider(Cmd x) async {
    final k = await _ctx('mouvements_stock', x['uuid'], x['acteurUuid']);
    if (k.etat == StatutValidation.valide.db) return;
    await MouvementStockRepository().valider(k.id, k.acteur);
  }

  static Future<void> _mouvementRefuser(Cmd x) async {
    final k = await _ctx('mouvements_stock', x['uuid'], x['acteurUuid']);
    if (k.etat == StatutValidation.refuse.db) return;
    await MouvementStockRepository().refuser(k.id, k.acteur);
  }

  // ---------- Sorties de caisse ----------

  static Future<void> _sortieEnregistrer(Cmd x) => Neon.transaction((c) async {
        final acteur = await _idDe(c, 'utilisateurs', x['enregistreParUuid']);
        final r = await c.queryOne(
          'INSERT INTO sorties_caisse (uuid, categorie, montant, beneficiaire, motif, justificatif, date_sortie, enregistre_par) '
          'VALUES (?::uuid,?,?::numeric,?,?,?,?::timestamptz,?) ON CONFLICT (uuid) DO NOTHING RETURNING id',
          [x['uuid'], x['categorie'], x['montant'], x['beneficiaire'], x['motif'], x['justificatif'], _ts(x['dateSortie']), acteur],
        );
        if (r != null) {
          await auditer(c, 'sorties_caisse', asInt(r['id']), ActionAudit.insert, null,
              jsonOf({'categorie': x['categorie'], 'montant': x['montant'], 'beneficiaire': x['beneficiaire']}), acteur);
        }
      });

  static Future<void> _sortieValider(Cmd x) async {
    final k = await _ctx('sorties_caisse', x['uuid'], x['acteurUuid']);
    if (k.etat == StatutValidation.valide.db) return;
    await SortieCaisseRepository().valider(k.id, k.acteur);
  }

  static Future<void> _sortieRefuser(Cmd x) async {
    final k = await _ctx('sorties_caisse', x['uuid'], x['acteurUuid']);
    if (k.etat == StatutValidation.refuse.db) return;
    await SortieCaisseRepository().refuser(k.id, k.acteur, x['motif'] ?? '');
  }
}

class _Ctx {
  final int id, acteur;
  final String? etat;
  final int? extra;
  _Ctx({required this.id, required this.acteur, this.etat, this.extra});
}
