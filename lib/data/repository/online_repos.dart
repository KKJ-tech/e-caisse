import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:postgres/postgres.dart' as pg;

import '../../core/exceptions.dart';
import '../../core/neon.dart';
import '../../core/password_hasher.dart';
import '../../core/utils.dart';
import '../models.dart';

/// JSON pour le journal d'audit (valeurs simples uniquement).
String jsonOf(Map<String, Object?> m) => jsonEncode(m);

/// Écrit une ligne d'audit DANS la transaction en cours.
Future<void> auditer(
  pg.Session s, String table, int id, ActionAudit action, String? ancienne, String? nouvelle, int utilisateurId,
  {String? ip}
) =>
    s.run(
      'INSERT INTO journal_audit (table_concernee, enregistrement_id, action, ancienne_valeur, '
      'nouvelle_valeur, adresse_ip, utilisateur_id) VALUES (?,?,?,?::jsonb,?::jsonb,?::inet,?)',
      [table, id, action.db, ancienne, nouvelle, ip, utilisateurId],
    );

DateTime _dt(Object? ms) => DateTime.fromMillisecondsSinceEpoch(asInt(ms), isUtc: true);
const _ms = r'(EXTRACT(EPOCH FROM %c)*1000)::bigint';
String _epoch(String col, [String? alias]) => '${_ms.replaceFirst('%c', col)} AS ${alias ?? col}';

// =====================================================================================
// Utilisateurs (en ligne uniquement : connexion et comptes)
// =====================================================================================

const _userCols =
    'id, identifiant, nom, prenom, telephone, mail, role::text AS role, statut_compte::text AS statut_compte, compteur_echecs';

Utilisateur _toUtilisateur(Map<String, dynamic> r) => Utilisateur(
      id: asInt(r['id']), identifiant: r['identifiant'] as String, nom: r['nom'] as String,
      prenom: r['prenom'] as String, telephone: r['telephone'] as String, mail: r['mail'] as String,
      role: DbRole.fromDb(r['role'] as String), statut: StatutCompte.fromDb(r['statut_compte'] as String),
      compteurEchecs: asInt(r['compteur_echecs']),
    );

class UtilisateurRepository {
  static const maxEchecs = 5;

  Future<Utilisateur> creer(NouvelUtilisateur n) async {
    if (n.motDePasse.length < 6) throw const ErrValidation('Mot de passe trop court (6 caractères minimum).');
    final hash = await PasswordHasher.hash(n.motDePasse);
    return Neon.transaction((s) async {
      final r = await s.queryOne(
        'INSERT INTO utilisateurs (identifiant, nom, prenom, telephone, mail, role, mot_de_passe_hash) '
        'VALUES (?,?,?,?,?,?,?) RETURNING $_userCols',
        [n.identifiant, n.nom, n.prenom, n.telephone, n.mail, n.role.db, hash],
      );
      return _toUtilisateur(r!);
    });
  }

  /// Vérifie identifiant + mot de passe. Après [maxEchecs] échecs le compte passe à « bloque ».
  /// Lève ErrAuthentification si refusé.
  Future<Utilisateur> authentifier(String identifiant, String motDePasse) async {
    // Le compteur d'échecs doit être validé même si on lève ensuite une erreur :
    // on décide dans la transaction, on lève après le commit.
    final (user, erreur) = await Neon.transaction<(Utilisateur?, String?)>((s) async {
      final row = await s.queryOne(
          'SELECT $_userCols, mot_de_passe_hash FROM utilisateurs WHERE identifiant = ? FOR UPDATE', [identifiant]);
      if (row == null) return (null, 'Identifiants invalides');
      final u = _toUtilisateur(row);
      switch (u.statut) {
        case StatutCompte.bloque:
          return (null, 'Compte bloqué : contactez un administrateur');
        case StatutCompte.desactive:
          return (null, 'Compte désactivé');
        case StatutCompte.actif:
          break;
      }
      if (await PasswordHasher.verify(motDePasse, row['mot_de_passe_hash'] as String)) {
        await s.run('UPDATE utilisateurs SET compteur_echecs = 0 WHERE id = ?', [u.id]);
        return (u.copyWith(compteurEchecs: 0), null);
      }
      final n = u.compteurEchecs + 1;
      final bloque = n >= maxEchecs;
      await s.run('UPDATE utilisateurs SET compteur_echecs = ?, statut_compte = ? WHERE id = ?',
          [n, bloque ? StatutCompte.bloque.db : StatutCompte.actif.db, u.id]);
      return (null, bloque ? 'Compte bloqué après $maxEchecs échecs' : 'Identifiants invalides');
    });
    return user ?? (throw ErrAuthentification(erreur ?? 'Identifiants invalides'));
  }

  Future<Utilisateur?> parId(int id) => Neon.read((s) async {
        final r = await s.queryOne('SELECT $_userCols FROM utilisateurs WHERE id = ?', [id]);
        return r == null ? null : _toUtilisateur(r);
      });

  Future<Utilisateur?> parIdentifiant(String identifiant) => Neon.read((s) async {
        final r = await s.queryOne('SELECT $_userCols FROM utilisateurs WHERE identifiant = ?', [identifiant]);
        return r == null ? null : _toUtilisateur(r);
      });

  Future<List<Utilisateur>> lister({DbRole? role, StatutCompte? statut}) => Neon.read((s) async {
        final w = <String>[];
        final p = <Object?>[];
        if (role != null) { w.add('role::text = ?'); p.add(role.db); }
        if (statut != null) { w.add('statut_compte::text = ?'); p.add(statut.db); }
        final where = w.isEmpty ? '' : 'WHERE ${w.join(' AND ')}';
        final rows = await s.queryList('SELECT $_userCols FROM utilisateurs $where ORDER BY nom, prenom', p);
        return rows.map(_toUtilisateur).toList();
      });

  Future<Utilisateur> modifier(int id, String nom, String prenom, String telephone, String mail) => Neon.transaction((s) async {
        final r = await s.queryOne(
            'UPDATE utilisateurs SET nom=?, prenom=?, telephone=?, mail=? WHERE id=? RETURNING $_userCols',
            [nom, prenom, telephone, mail, id]);
        if (r == null) throw ErrNonTrouve('Utilisateur $id introuvable');
        return _toUtilisateur(r);
      });

  Future<void> changerRole(int id, DbRole role) => Neon.transaction((s) async {
        if (await s.run('UPDATE utilisateurs SET role = ? WHERE id = ?', [role.db, id]) == 0) {
          throw ErrNonTrouve('Utilisateur $id introuvable');
        }
      });

  /// Remet aussi le compteur d'échecs à 0 (utile pour débloquer un compte).
  Future<void> changerStatut(int id, StatutCompte statut) => Neon.transaction((s) async {
        if (await s.run('UPDATE utilisateurs SET statut_compte = ?, compteur_echecs = 0 WHERE id = ?', [statut.db, id]) == 0) {
          throw ErrNonTrouve('Utilisateur $id introuvable');
        }
      });

  Future<void> changerMotDePasse(int id, String ancien, String nouveau) async {
    if (nouveau.length < 6) throw const ErrValidation('Mot de passe trop court (6 caractères minimum).');
    await Neon.transaction((s) async {
      final r = await s.queryOne('SELECT mot_de_passe_hash FROM utilisateurs WHERE id = ? FOR UPDATE', [id]) ??
          (throw ErrNonTrouve('Utilisateur $id introuvable'));
      if (!await PasswordHasher.verify(ancien, r['mot_de_passe_hash'] as String)) {
        throw const ErrAuthentification('Ancien mot de passe incorrect');
      }
      await s.run('UPDATE utilisateurs SET mot_de_passe_hash = ? WHERE id = ?', [await PasswordHasher.hash(nouveau), id]);
    });
  }

  /// Réinitialisation par un admin (sans ancien mot de passe).
  Future<void> reinitialiserMotDePasse(int id, String nouveau) async {
    if (nouveau.length < 6) throw const ErrValidation('Mot de passe trop court (6 caractères minimum).');
    final hash = await PasswordHasher.hash(nouveau);
    await Neon.transaction((s) async {
      if (await s.run('UPDATE utilisateurs SET mot_de_passe_hash = ?, compteur_echecs = 0 WHERE id = ?', [hash, id]) == 0) {
        throw ErrNonTrouve('Utilisateur $id introuvable');
      }
    });
  }
}

// =====================================================================================
// Sessions et audit (en ligne uniquement)
// =====================================================================================

final _sessionCols =
    'id, ${_epoch('heure_connexion')}, ${_epoch('heure_deconnexion')}, motif_fin::text AS motif_fin, '
    'adresse_ip::text AS adresse_ip, appareil, utilisateur_id';

SessionUtilisateur _toSession(Map<String, dynamic> r) => SessionUtilisateur(
      id: asInt(r['id']), heureConnexion: _dt(r['heure_connexion']),
      heureDeconnexion: r['heure_deconnexion'] == null ? null : _dt(r['heure_deconnexion']),
      motifFin: r['motif_fin'] == null ? null : MotifFinSession.fromDb(r['motif_fin'] as String),
      adresseIp: asStrN(r['adresse_ip']), appareil: r['appareil'] as String?, utilisateurId: asInt(r['utilisateur_id']),
    );

class SessionRepository {
  /// À appeler juste après un login réussi. Garde l'id retourné pour fermer la session plus tard.
  Future<SessionUtilisateur> ouvrir(int utilisateurId, {String? appareil, String? adresseIp}) =>
      Neon.transaction((s) async {
        final r = await s.queryOne(
            'INSERT INTO sessions (utilisateur_id, appareil, adresse_ip) VALUES (?,?,?::inet) RETURNING $_sessionCols',
            [utilisateurId, appareil, adresseIp]);
        return _toSession(r!);
      });

  Future<void> fermer(int sessionId, {MotifFinSession motif = MotifFinSession.deconnexion}) => Neon.transaction((s) async {
        final n = await s.run(
            'UPDATE sessions SET heure_deconnexion = now(), motif_fin = ? WHERE id = ? AND heure_deconnexion IS NULL',
            [motif.db, sessionId]);
        if (n == 0) throw const ErrEtatInvalide('Session introuvable ou déjà fermée');
      });

  /// Ferme toutes les sessions ouvertes d'un utilisateur (blocage, déconnexion forcée...). Retourne le nombre fermé.
  Future<int> fermerToutes(int utilisateurId, {MotifFinSession motif = MotifFinSession.forcee}) =>
      Neon.transaction((s) => s.run(
          'UPDATE sessions SET heure_deconnexion = now(), motif_fin = ? WHERE utilisateur_id = ? AND heure_deconnexion IS NULL',
          [motif.db, utilisateurId]));

  Future<List<SessionUtilisateur>> ouvertes({int? utilisateurId}) => Neon.read((s) async {
        final rows = utilisateurId == null
            ? await s.queryList('SELECT $_sessionCols FROM sessions WHERE heure_deconnexion IS NULL ORDER BY heure_connexion DESC')
            : await s.queryList(
                'SELECT $_sessionCols FROM sessions WHERE utilisateur_id = ? AND heure_deconnexion IS NULL ORDER BY heure_connexion DESC',
                [utilisateurId]);
        return rows.map(_toSession).toList();
      });

  Future<List<SessionUtilisateur>> historique(int utilisateurId, {int limite = 50}) => Neon.read((s) async {
        final rows = await s.queryList(
            'SELECT $_sessionCols FROM sessions WHERE utilisateur_id = ? ORDER BY heure_connexion DESC LIMIT ?',
            [utilisateurId, limite]);
        return rows.map(_toSession).toList();
      });
}

final _auditCols =
    'id, ${_epoch('date_action')}, table_concernee, enregistrement_id, action::text AS action, '
    'ancienne_valeur::text AS ancienne_valeur, nouvelle_valeur::text AS nouvelle_valeur, '
    'adresse_ip::text AS adresse_ip, utilisateur_id';

EntreeAudit _toAudit(Map<String, dynamic> r) => EntreeAudit(
      id: asInt(r['id']), dateAction: _dt(r['date_action']), table: r['table_concernee'] as String,
      enregistrementId: asInt(r['enregistrement_id']), action: ActionAudit.fromDb(r['action'] as String),
      ancienneValeurJson: r['ancienne_valeur'] as String?, nouvelleValeurJson: r['nouvelle_valeur'] as String?,
      adresseIp: asStrN(r['adresse_ip']), utilisateurId: asInt(r['utilisateur_id']),
    );

class AuditRepository {
  Future<void> enregistrer(
    String table, int enregistrementId, ActionAudit action, String? ancienneJson, String? nouvelleJson, int utilisateurId,
    {String? ip}
  ) =>
      Neon.transaction((s) => auditer(s, table, enregistrementId, action, ancienneJson, nouvelleJson, utilisateurId, ip: ip));

  Future<List<EntreeAudit>> historique(String table, int enregistrementId) => Neon.read((s) async {
        final rows = await s.queryList(
            'SELECT $_auditCols FROM journal_audit WHERE table_concernee = ? AND enregistrement_id = ? ORDER BY date_action DESC',
            [table, enregistrementId]);
        return rows.map(_toAudit).toList();
      });

  Future<List<EntreeAudit>> recents({int limite = 100, int? utilisateurId}) => Neon.read((s) async {
        final rows = utilisateurId == null
            ? await s.queryList('SELECT $_auditCols FROM journal_audit ORDER BY date_action DESC LIMIT ?', [limite])
            : await s.queryList(
                'SELECT $_auditCols FROM journal_audit WHERE utilisateur_id = ? ORDER BY date_action DESC LIMIT ?',
                [utilisateurId, limite]);
        return rows.map(_toAudit).toList();
      });
}

// =====================================================================================
// Opérations rejouées sur Neon par la synchronisation (mêmes règles, même audit que Kotlin).
// Les variantes « création directe en ligne » ne sont plus nécessaires : l'app crée tout
// dans la base locale, puis l'outbox rejoue ces opérations (voir remote_executor.dart).
// =====================================================================================

int _calculerStock(TypeMouvement type, int ancien, int quantite) {
  final nouveau = switch (type) {
    TypeMouvement.entree => ancien + quantite,
    TypeMouvement.sortie || TypeMouvement.perte => ancien - quantite,
    TypeMouvement.ajustement || TypeMouvement.inventaire => quantite,
  };
  if (nouveau < 0) throw ErrStockInsuffisant('Stock insuffisant (actuel : $ancien, retrait : $quantite)');
  return nouveau;
}

class ProduitRepository {
  /// Modifie nom / prix / code-barres. Le stock ne se modifie QUE via un mouvement de stock.
  Future<void> modifier(int id, String nom, Decimal prix, String codeBarre, int acteurId) => Neon.transaction((s) async {
        final avant = await s.queryOne(
                'SELECT nom, prix::text AS prix, code_barre FROM produits WHERE id = ? FOR UPDATE', [id]) ??
            (throw ErrNonTrouve('Produit $id introuvable'));
        await s.run('UPDATE produits SET nom=?, prix=?::numeric, code_barre=? WHERE id=?', [nom, plain(prix), codeBarre, id]);
        await auditer(
          s, 'produits', id, ActionAudit.update,
          jsonOf({'nom': avant['nom'], 'prix': avant['prix'], 'code_barre': avant['code_barre']}),
          jsonOf({'nom': nom, 'prix': plain(prix), 'code_barre': codeBarre}), acteurId,
        );
      });

  /// On désactive au lieu de supprimer (les commandes passées gardent leur historique).
  Future<void> definirActif(int id, bool actif, int acteurId) => Neon.transaction((s) async {
        if (await s.run('UPDATE produits SET actif = ? WHERE id = ?', [actif, id]) == 0) {
          throw ErrNonTrouve('Produit $id introuvable');
        }
        await auditer(s, 'produits', id, ActionAudit.update, null, jsonOf({'actif': actif}), acteurId);
      });
}

class CommandeRepository {
  /// Annule une commande EN ATTENTE (justification obligatoire) et remet les quantités en stock.
  Future<void> annuler(int commandeId, String justification, int acteurId) async {
    if (justification.trim().isEmpty) throw const ErrValidation("La justification d'annulation est obligatoire");
    await Neon.transaction((s) async {
      final cmd = await s.queryOne('SELECT statut::text AS statut FROM commandes WHERE id = ? FOR UPDATE', [commandeId]) ??
          (throw ErrNonTrouve('Commande $commandeId introuvable'));
      final avant = cmd['statut'] as String;
      if (avant != StatutCommande.enAttente.db) {
        throw ErrEtatInvalide("Seule une commande en attente peut être annulée (statut actuel : $avant)");
      }
      final lignes = await s.queryList(
          'SELECT produit_id, quantite FROM lignes_commande WHERE commande_id = ? ORDER BY produit_id', [commandeId]);
      for (final l in lignes) {
        await s.run('UPDATE produits SET quantite_stock = quantite_stock + ? WHERE id = ?', [asInt(l['quantite']), asInt(l['produit_id'])]);
      }
      // Les paiements encore en attente de cette commande n'ont plus d'objet : on les rejette
      await s.run(
          "UPDATE paiements SET statut = 'rejete', date_validation = now(), valide_par = ? WHERE commande_id = ? AND statut = 'en_attente'",
          [acteurId, commandeId]);
      await s.run("UPDATE commandes SET statut = 'annulee', justification_annulation = ? WHERE id = ?",
          [justification.trim(), commandeId]);
      await auditer(s, 'commandes', commandeId, ActionAudit.update, jsonOf({'statut': avant}),
          jsonOf({'statut': 'annulee', 'justification': justification.trim()}), acteurId);
    });
  }
}

class PaiementRepository {
  /// Valide un paiement. Pour Mobile Money, on peut lier le SMS de l'opérateur (messageId) :
  /// le message doit être non rapproché et son montant identique.
  /// La commande passe à « payee » quand la somme des paiements validés couvre son total.
  Future<void> valider(int paiementId, int validePar, [int? messageId]) =>
      Neon.transaction((s) => _validerTx(s, paiementId, validePar, messageId));

  static Future<void> _validerTx(pg.Session s, int paiementId, int validePar, int? messageId) async {
    final p = await s.queryOne(
            'SELECT statut::text AS statut, type_paiement::text AS type_paiement, montant::text AS montant, '
            'commande_id, numero_expediteur FROM paiements WHERE id = ? FOR UPDATE',
            [paiementId]) ??
        (throw ErrNonTrouve('Paiement $paiementId introuvable'));
    if (p['statut'] != StatutPaiement.enAttente.db) throw ErrEtatInvalide('Paiement déjà traité (${p['statut']})');
    if (p['type_paiement'] == TypePaiement.especes.db && messageId != null) {
      throw const ErrValidation('Un paiement en espèces ne peut pas être lié à un message');
    }

    if (messageId != null) {
      final m = await s.queryOne(
              'SELECT montant::text AS montant, statut_rapprochement::text AS statut FROM messages_transfert WHERE id = ? FOR UPDATE',
              [messageId]) ??
          (throw ErrNonTrouve('Message $messageId introuvable'));
      if (m['statut'] != StatutRapprochement.nonRapproche.db) throw const ErrEtatInvalide('Ce message est déjà rapproché');
      if (decOf(m['montant']).compareTo(decOf(p['montant'])) != 0) {
        throw ErrValidation('Montant du message (${m['montant']}) différent du paiement (${p['montant']})');
      }
      await s.run("UPDATE messages_transfert SET statut_rapprochement = 'rapproche' WHERE id = ?", [messageId]);
    }

    await s.run(
        "UPDATE paiements SET statut = 'valide', date_validation = now(), valide_par = ?, message_id = ? WHERE id = ?",
        [validePar, messageId, paiementId]);

    final commandeId = asInt(p['commande_id']);
    final cmd = await s.queryOne('SELECT statut::text AS statut FROM commandes WHERE id = ? FOR UPDATE', [commandeId]);
    if (cmd!['statut'] == StatutCommande.annulee.db) throw const ErrEtatInvalide('La commande est annulée');
    final paye = decOf((await s.queryOne(
        "SELECT COALESCE(SUM(montant),0)::text AS t FROM paiements WHERE commande_id = ? AND statut = 'valide'", [commandeId]))!['t']);
    final total = decOf((await s.queryOne(
        'SELECT COALESCE(SUM(quantite * prix_unitaire), 0)::text AS t FROM lignes_commande WHERE commande_id = ?', [commandeId]))!['t']);
    if (paye >= total) {
      await s.run("UPDATE commandes SET statut = 'payee', numero_client_payeur = COALESCE(?, numero_client_payeur) WHERE id = ?",
          [p['numero_expediteur'], commandeId]);
    }
    await auditer(s, 'paiements', paiementId, ActionAudit.update, jsonOf({'statut': 'en_attente'}),
        jsonOf({'statut': 'valide', 'message_id': messageId}), validePar);
  }

  Future<void> rejeter(int paiementId, int validePar) => Neon.transaction((s) async {
        final p = await s.queryOne('SELECT statut::text AS statut FROM paiements WHERE id = ? FOR UPDATE', [paiementId]) ??
            (throw ErrNonTrouve('Paiement $paiementId introuvable'));
        if (p['statut'] != StatutPaiement.enAttente.db) throw ErrEtatInvalide('Paiement déjà traité (${p['statut']})');
        await s.run("UPDATE paiements SET statut = 'rejete', date_validation = now(), valide_par = ? WHERE id = ?",
            [validePar, paiementId]);
        await auditer(s, 'paiements', paiementId, ActionAudit.update, jsonOf({'statut': 'en_attente'}),
            jsonOf({'statut': 'rejete'}), validePar);
      });

  /// Enregistre la remise de l'argent à la personne qui récupère la caisse (paiement validé uniquement).
  Future<void> remettreEnCaisse(int paiementId, int recuperePar) => Neon.transaction((s) async {
        final p = await s.queryOne(
                'SELECT statut::text AS statut, date_remise_caisse FROM paiements WHERE id = ? FOR UPDATE', [paiementId]) ??
            (throw ErrNonTrouve('Paiement $paiementId introuvable'));
        if (p['statut'] != StatutPaiement.valide.db) throw const ErrEtatInvalide('Seul un paiement validé peut être remis en caisse');
        if (p['date_remise_caisse'] != null) throw const ErrEtatInvalide('Déjà remis en caisse');
        await s.run('UPDATE paiements SET date_remise_caisse = now(), recupere_par = ? WHERE id = ?', [recuperePar, paiementId]);
        await auditer(s, 'paiements', paiementId, ActionAudit.update, null, jsonOf({'recupere_par': recuperePar}), recuperePar);
      });
}

class MessageTransfertRepository {
  /// Marque un message non rapproché comme anomalie (montant/référence incohérents).
  Future<void> signalerAnomalie(int id, int acteurId) => Neon.transaction((s) async {
        final n = await s.run(
            "UPDATE messages_transfert SET statut_rapprochement = 'anomalie' WHERE id = ? AND statut_rapprochement = 'non_rapproche'",
            [id]);
        if (n == 0) throw const ErrEtatInvalide('Message introuvable ou déjà traité');
        await auditer(s, 'messages_transfert', id, ActionAudit.update, null, jsonOf({'statut_rapprochement': 'anomalie'}), acteurId);
      });
}

class MouvementStockRepository {
  /// Valide : recalcule sur le stock RÉEL du moment, met à jour le produit et fige ancienne/nouvelle valeur.
  Future<void> valider(int mouvementId, int validePar) => Neon.transaction((s) async {
        final m = await s.queryOne(
                'SELECT statut::text AS statut, type_action::text AS type_action, quantite, produit_id FROM mouvements_stock WHERE id = ? FOR UPDATE',
                [mouvementId]) ??
            (throw ErrNonTrouve('Mouvement $mouvementId introuvable'));
        if (m['statut'] != StatutValidation.enAttente.db) throw ErrEtatInvalide('Mouvement déjà traité (${m['statut']})');
        final produitId = asInt(m['produit_id']);
        final stockRow = await s.queryOne('SELECT quantite_stock FROM produits WHERE id = ? FOR UPDATE', [produitId]) ??
            (throw ErrNonTrouve('Produit $produitId introuvable'));
        final stock = asInt(stockRow['quantite_stock']);
        final nouveau = _calculerStock(TypeMouvement.fromDb(m['type_action'] as String), stock, asInt(m['quantite']));
        await s.run('UPDATE produits SET quantite_stock = ? WHERE id = ?', [nouveau, produitId]);
        await s.run(
            "UPDATE mouvements_stock SET statut = 'valide', date_validation = now(), valide_par = ?, ancienne_valeur = ?, nouvelle_valeur = ? WHERE id = ?",
            [validePar, stock, nouveau, mouvementId]);
        await auditer(s, 'mouvements_stock', mouvementId, ActionAudit.update, jsonOf({'statut': 'en_attente'}),
            jsonOf({'statut': 'valide', 'ancienne': stock, 'nouvelle': nouveau}), validePar);
      });

  Future<void> refuser(int mouvementId, int validePar) => Neon.transaction((s) async {
        final m = await s.queryOne('SELECT statut::text AS statut FROM mouvements_stock WHERE id = ? FOR UPDATE', [mouvementId]) ??
            (throw ErrNonTrouve('Mouvement $mouvementId introuvable'));
        if (m['statut'] != StatutValidation.enAttente.db) throw ErrEtatInvalide('Mouvement déjà traité (${m['statut']})');
        await s.run("UPDATE mouvements_stock SET statut = 'refuse', date_validation = now(), valide_par = ? WHERE id = ?",
            [validePar, mouvementId]);
        await auditer(s, 'mouvements_stock', mouvementId, ActionAudit.update, jsonOf({'statut': 'en_attente'}),
            jsonOf({'statut': 'refuse'}), validePar);
      });
}

class SortieCaisseRepository {
  Future<void> _verrouiller(pg.Session s, int id) async {
    final r = await s.queryOne('SELECT statut::text AS statut FROM sorties_caisse WHERE id = ? FOR UPDATE', [id]) ??
        (throw ErrNonTrouve('Sortie de caisse $id introuvable'));
    if (r['statut'] != StatutValidation.enAttente.db) throw ErrEtatInvalide('Sortie déjà traitée (${r['statut']})');
  }

  Future<void> valider(int id, int validePar) => Neon.transaction((s) async {
        await _verrouiller(s, id);
        await s.run("UPDATE sorties_caisse SET statut = 'valide', date_validation = now(), valide_par = ? WHERE id = ?", [validePar, id]);
        await auditer(s, 'sorties_caisse', id, ActionAudit.update, jsonOf({'statut': 'en_attente'}), jsonOf({'statut': 'valide'}), validePar);
      });

  Future<void> refuser(int id, int validePar, String motifRefus) async {
    if (motifRefus.trim().isEmpty) throw const ErrValidation('Le motif de refus est obligatoire');
    await Neon.transaction((s) async {
      await _verrouiller(s, id);
      await s.run(
          "UPDATE sorties_caisse SET statut = 'refuse', date_validation = now(), valide_par = ?, motif_refus = ? WHERE id = ?",
          [validePar, motifRefus.trim(), id]);
      await auditer(s, 'sorties_caisse', id, ActionAudit.update, jsonOf({'statut': 'en_attente'}),
          jsonOf({'statut': 'refuse', 'motif_refus': motifRefus.trim()}), validePar);
    });
  }
}
