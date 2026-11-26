import '../../core/neon.dart';
import '../../core/utils.dart';
import '../local/entities.dart';
import '../local/local_db.dart';

/// Télécharge l'état du serveur dans la base locale (autres appareils, SMS reçus, validations du caissier...).
///
/// Règle d'or : une ligne locale avec synced = 0 (modification pas encore acceptée par le serveur)
/// n'est JAMAIS écrasée. Le téléchargement n'a lieu qu'après l'envoi de la file.
/// Fenêtre : les [fenetreJours] derniers jours + tout ce qui est encore « en attente ».
/// Référentiels (utilisateurs, produits, numéros) : téléchargés en entier.
///
/// Les colonnes date sont lues en millisecondes (EXTRACT(EPOCH ...)) : elles doivent être de type timestamptz.
class RemotePull {
  static const fenetreJours = 30;

  static String _ms(String col, String alias) => '(EXTRACT(EPOCH FROM $col)*1000)::bigint AS $alias';
  static int? _msN(Object? v) => v == null ? null : asInt(v);

  static Future<void> tirer(LocalDb db) async {
    final depuis = DateTime.now().toUtc().subtract(const Duration(days: fenetreJours)).toIso8601String();

    final s = await Neon.read((c) async {
      final utilisateurs = (await c.queryList(
        'SELECT uuid::text AS uuid, id, identifiant, nom, prenom, telephone, mail, role::text AS role, '
        'statut_compte::text AS statut_compte FROM utilisateurs',
      ))
          .map((r) => UtilisateurEntity(
                uuid: r['uuid'], serverId: asInt(r['id']), identifiant: r['identifiant'], nom: r['nom'],
                prenom: r['prenom'], telephone: r['telephone'], mail: r['mail'], role: r['role'], statut: r['statut_compte'],
              ))
          .toList();

      final produits = (await c.queryList(
        'SELECT uuid::text AS uuid, id, nom, prix::text AS prix, quantite_stock, code_barre, actif, seuil_alerte, '
        'statut_validation::text AS statut_validation FROM produits',
      ))
          .map((r) => ProduitEntity(
                uuid: r['uuid'], serverId: asInt(r['id']), nom: r['nom'], prix: decOf(r['prix']).toString(),
                quantiteStock: asInt(r['quantite_stock']), codeBarre: r['code_barre'], actif: r['actif'] == true,
                synced: true, seuilAlerte: asInt(r['seuil_alerte']), statutValidation: r['statut_validation'],
              ))
          .toList();

      final numeros = (await c.queryList('SELECT uuid::text AS uuid, id, operateur, numero FROM numeros_reception'))
          .map((r) => NumeroReceptionEntity(
              uuid: r['uuid'], serverId: asInt(r['id']), operateur: r['operateur'], numero: r['numero']))
          .toList();

      final commandes = (await c.queryList(
        'SELECT c.uuid::text AS uuid, c.id, ${_ms('c.date_commande', 'date_commande')}, c.statut::text AS statut, '
        'c.numero_client_payeur, c.justification_annulation, u.uuid::text AS serveur_uuid '
        'FROM commandes c JOIN utilisateurs u ON u.id = c.serveur_id '
        "WHERE c.date_commande >= ?::timestamptz OR c.statut::text = 'en_attente'",
        [depuis],
      ))
          .map((r) => CommandeEntity(
                uuid: r['uuid'], serverId: asInt(r['id']), dateCommande: asInt(r['date_commande']), statut: r['statut'],
                numeroClientPayeur: r['numero_client_payeur'], justificationAnnulation: r['justification_annulation'],
                serveurUuid: r['serveur_uuid'], synced: true,
              ))
          .toList();

      final lignes = (await c.queryList(
        'SELECT c.uuid::text AS commande_uuid, p.uuid::text AS produit_uuid, l.quantite, l.prix_unitaire::text AS prix_unitaire '
        'FROM lignes_commande l JOIN commandes c ON c.id = l.commande_id JOIN produits p ON p.id = l.produit_id '
        "WHERE c.date_commande >= ?::timestamptz OR c.statut::text = 'en_attente'",
        [depuis],
      ))
          .map((r) => LigneCommandeEntity(
              r['commande_uuid'], r['produit_uuid'], asInt(r['quantite']), decOf(r['prix_unitaire']).toString()))
          .toList();

      final paiements = (await c.queryList(
        'SELECT p.uuid::text AS uuid, p.id, p.type_paiement::text AS type_paiement, p.montant::text AS montant, '
        '${_ms('p.date_paiement', 'date_paiement')}, p.statut::text AS statut, ${_ms('p.date_validation', 'date_validation')}, '
        'p.reference_transaction, p.numero_expediteur, ${_ms('p.date_remise_caisse', 'date_remise_caisse')}, '
        'c.uuid::text AS commande_uuid, g.uuid::text AS genere_uuid, v.uuid::text AS valide_uuid, '
        'r.uuid::text AS recupere_uuid, m.uuid::text AS message_uuid '
        'FROM paiements p JOIN commandes c ON c.id = p.commande_id JOIN utilisateurs g ON g.id = p.genere_par '
        'LEFT JOIN utilisateurs v ON v.id = p.valide_par LEFT JOIN utilisateurs r ON r.id = p.recupere_par '
        'LEFT JOIN messages_transfert m ON m.id = p.message_id '
        "WHERE p.date_paiement >= ?::timestamptz OR p.statut::text = 'en_attente' "
        "OR (p.statut::text = 'valide' AND p.date_remise_caisse IS NULL)",
        [depuis],
      ))
          .map((r) => PaiementEntity(
                uuid: r['uuid'], serverId: asInt(r['id']), type: r['type_paiement'], montant: decOf(r['montant']).toString(),
                datePaiement: asInt(r['date_paiement']), statut: r['statut'], dateValidation: _msN(r['date_validation']),
                referenceTransaction: r['reference_transaction'], numeroExpediteur: r['numero_expediteur'],
                dateRemiseCaisse: _msN(r['date_remise_caisse']), commandeUuid: r['commande_uuid'],
                genereParUuid: r['genere_uuid'], valideParUuid: r['valide_uuid'], recupereParUuid: r['recupere_uuid'],
                messageUuid: r['message_uuid'], synced: true,
              ))
          .toList();

      final messages = (await c.queryList(
        'SELECT m.uuid::text AS uuid, m.id, m.operateur, m.montant::text AS montant, m.numero_expediteur, '
        'm.reference_transaction, ${_ms('m.date_reception', 'date_reception')}, '
        'm.statut_rapprochement::text AS statut_rapprochement, n.uuid::text AS numero_uuid, u.uuid::text AS notifie_uuid '
        'FROM messages_transfert m JOIN numeros_reception n ON n.id = m.numero_reception_id '
        'LEFT JOIN utilisateurs u ON u.id = m.utilisateur_notifie_id '
        "WHERE m.date_reception >= ?::timestamptz OR m.statut_rapprochement::text = 'non_rapproche'",
        [depuis],
      ))
          .map((r) => MessageTransfertEntity(
                uuid: r['uuid'], serverId: asInt(r['id']), operateur: r['operateur'], montant: decOf(r['montant']).toString(),
                numeroExpediteur: r['numero_expediteur'], referenceTransaction: r['reference_transaction'],
                dateReception: asInt(r['date_reception']), statutRapprochement: r['statut_rapprochement'],
                numeroReceptionUuid: r['numero_uuid'], utilisateurNotifieUuid: r['notifie_uuid'],
              ))
          .toList();

      final mouvements = (await c.queryList(
        'SELECT mv.uuid::text AS uuid, mv.id, mv.type_action::text AS type_action, mv.quantite, mv.ancienne_valeur, '
        'mv.nouvelle_valeur, ${_ms('mv.date_action', 'date_action')}, mv.statut::text AS statut, '
        '${_ms('mv.date_validation', 'date_validation')}, p.uuid::text AS produit_uuid, '
        'e.uuid::text AS effectue_uuid, v.uuid::text AS valide_uuid '
        'FROM mouvements_stock mv JOIN produits p ON p.id = mv.produit_id JOIN utilisateurs e ON e.id = mv.effectue_par '
        'LEFT JOIN utilisateurs v ON v.id = mv.valide_par '
        "WHERE mv.date_action >= ?::timestamptz OR mv.statut::text = 'en_attente'",
        [depuis],
      ))
          .map((r) => MouvementStockEntity(
                uuid: r['uuid'], serverId: asInt(r['id']), type: r['type_action'], quantite: asInt(r['quantite']),
                ancienneValeur: asInt(r['ancienne_valeur']), nouvelleValeur: asInt(r['nouvelle_valeur']),
                dateAction: asInt(r['date_action']), statut: r['statut'], dateValidation: _msN(r['date_validation']),
                produitUuid: r['produit_uuid'], effectueParUuid: r['effectue_uuid'], valideParUuid: r['valide_uuid'],
                synced: true,
              ))
          .toList();

      final sorties = (await c.queryList(
        'SELECT s.uuid::text AS uuid, s.id, s.categorie, s.montant::text AS montant, s.beneficiaire, s.motif, '
        's.justificatif, ${_ms('s.date_sortie', 'date_sortie')}, s.statut::text AS statut, '
        '${_ms('s.date_validation', 'date_validation')}, s.motif_refus, e.uuid::text AS enregistre_uuid, '
        'v.uuid::text AS valide_uuid '
        'FROM sorties_caisse s JOIN utilisateurs e ON e.id = s.enregistre_par '
        'LEFT JOIN utilisateurs v ON v.id = s.valide_par '
        "WHERE s.date_sortie >= ?::timestamptz OR s.statut::text = 'en_attente'",
        [depuis],
      ))
          .map((r) => SortieCaisseEntity(
                uuid: r['uuid'], serverId: asInt(r['id']), categorie: r['categorie'], montant: decOf(r['montant']).toString(),
                beneficiaire: r['beneficiaire'], motif: r['motif'], justificatif: r['justificatif'],
                dateSortie: asInt(r['date_sortie']), statut: r['statut'], dateValidation: _msN(r['date_validation']),
                motifRefus: r['motif_refus'], enregistreParUuid: r['enregistre_uuid'], valideParUuid: r['valide_uuid'],
                synced: true,
              ))
          .toList();

      return (utilisateurs, produits, numeros, commandes, lignes, paiements, messages, mouvements, sorties);
    });

    final (utilisateurs, produits, numeros, commandes, lignes, paiements, messages, mouvements, sorties) = s;

    await db.withTransaction((tx) async {
      // Référentiels
      await tx.utilisateurs.upsertAll(utilisateurs);
      await tx.numeros.upsertAll(numeros);

      // Lignes modifiables : on protège ce qui n'est pas encore accepté par le serveur
      final pNon = (await tx.produits.uuidsNonSynchro()).toSet();
      await tx.produits.upsertAll(produits.where((p) => !pNon.contains(p.uuid)).toList());

      final cNon = (await tx.commandes.uuidsNonSynchro()).toSet();
      final cmds = commandes.where((x) => !cNon.contains(x.uuid)).toList();
      await tx.commandes.upsertAll(cmds);
      final ok = cmds.map((x) => x.uuid).toList();
      for (var i = 0; i < ok.length; i += 500) {
        await tx.commandes.supprimerLignes(ok.sublist(i, i + 500 > ok.length ? ok.length : i + 500));
      }
      final okSet = ok.toSet();
      await tx.commandes.upsertLignes(lignes.where((l) => okSet.contains(l.commandeUuid)).toList());

      final payNon = (await tx.paiements.uuidsNonSynchro()).toSet();
      await tx.paiements.upsertAll(paiements.where((x) => !payNon.contains(x.uuid)).toList());

      final mvNon = (await tx.mouvements.uuidsNonSynchro()).toSet();
      await tx.mouvements.upsertAll(mouvements.where((x) => !mvNon.contains(x.uuid)).toList());

      final soNon = (await tx.sorties.uuidsNonSynchro()).toSet();
      await tx.sorties.upsertAll(sorties.where((x) => !soNon.contains(x.uuid)).toList());

      // Messages : même SMS saisi localement sous un autre uuid → on garde la version du serveur
      for (final m in messages) {
        await tx.messages.supprimerDoublonsLocaux(m.operateur, m.referenceTransaction, m.uuid);
      }
      await tx.messages.upsertAll(messages);
    });
  }
}
