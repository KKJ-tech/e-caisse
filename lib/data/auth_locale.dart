import 'package:connectivity_plus/connectivity_plus.dart';

import '../core/exceptions.dart';
import '../core/password_hasher.dart';
import 'local/entities.dart';
import 'local/local_db.dart';
import 'models.dart';

/// Connexion hors-ligne.
///
/// Quand un utilisateur se connecte EN LIGNE (mot de passe vérifié par Neon), on garde sur le téléphone
/// une empreinte PBKDF2 de son mot de passe (jamais le mot de passe lui-même, jamais le hash du serveur).
/// Sans Internet, la connexion est vérifiée avec cette empreinte.
/// Prérequis : chaque utilisateur doit s'être connecté au moins une fois en ligne sur cet appareil.
class AuthLocale {
  static const maxEchecs = 5;
  final LocalDb db;
  AuthLocale(this.db);

  /// true si l'appareil a une connexion Internet active (évite d'attendre un délai d'expiration).
  static Future<bool> reseauDisponible() async {
    try {
      final r = await Connectivity().checkConnectivity();
      return r.isNotEmpty && !r.contains(ConnectivityResult.none);
    } catch (_) {
      return true;
    }
  }

  /// À appeler après une connexion EN LIGNE réussie.
  Future<void> memoriser(Utilisateur user, String uuid, String motDePasse) async {
    final hash = await PasswordHasher.hash(motDePasse);
    await db.d.comptes.upsert(CompteLocalEntity(
      uuid: uuid, identifiant: user.identifiant, hash: hash, role: user.role.db, nom: user.nom,
      prenom: user.prenom, telephone: user.telephone, mail: user.mail, serverId: user.id, echecs: 0, bloque: false,
    ));
  }

  /// Vérifie la connexion sans Internet. Lève ErrAuthentification si refusée.
  Future<Utilisateur> verifier(String identifiant, String motDePasse) async {
    final c = await db.d.comptes.parIdentifiant(identifiant) ??
        (throw const ErrAuthentification(
            'Pas de connexion Internet : une première connexion en ligne est nécessaire sur cet appareil'));
    if (c.bloque) {
      throw const ErrAuthentification('Compte bloqué : reconnectez-vous en ligne ou contactez un administrateur');
    }
    if (await PasswordHasher.verify(motDePasse, c.hash)) {
      if (c.echecs != 0) await db.d.comptes.upsert(c.copyWith(echecs: 0));
      return Utilisateur(
        id: c.serverId, identifiant: c.identifiant, nom: c.nom, prenom: c.prenom, telephone: c.telephone,
        mail: c.mail, role: DbRole.fromDb(c.role), statut: StatutCompte.actif, compteurEchecs: 0,
      );
    }
    final n = c.echecs + 1;
    final bloque = n >= maxEchecs;
    await db.d.comptes.upsert(c.copyWith(echecs: n, bloque: bloque));
    throw ErrAuthentification(bloque ? 'Compte bloqué après $maxEchecs échecs' : 'Identifiants invalides');
  }

  /// Le serveur a dit « compte bloqué / désactivé » : on interdit aussi la connexion hors-ligne.
  Future<void> bloquer(String identifiant) async {
    final c = await db.d.comptes.parIdentifiant(identifiant);
    if (c != null) await db.d.comptes.upsert(c.copyWith(bloque: true));
  }

  /// Mode test hors-ligne : un utilisateur actif de ce rôle parmi ceux déjà téléchargés.
  Future<Utilisateur?> utilisateurLocal(DbRole role) async {
    final u = await db.d.comptes.premierUtilisateurActif(role.db);
    if (u == null) return null;
    return Utilisateur(
      id: u.serverId ?? -1, identifiant: u.identifiant, nom: u.nom, prenom: u.prenom, telephone: u.telephone,
      mail: u.mail, role: role, statut: StatutCompte.actif, compteurEchecs: 0,
    );
  }
}
