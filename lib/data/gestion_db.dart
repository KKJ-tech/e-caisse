import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import '../config/env.dart';
import '../core/db_config.dart';
import '../core/exceptions.dart';
import '../core/neon.dart';
import 'auth_locale.dart';
import 'local/local_db.dart';
import 'local/local_repositories.dart';
import 'models.dart';
import 'repository/online_repos.dart';
import 'sync/sync_engine.dart';

/// FAÇADE UNIQUE de la couche de données — version « local d'abord ».
///
///     // Une seule fois, dans main()
///     await GestionDb.init();
///
///     // Ensuite, depuis le contrôleur : tout passe par la base du téléphone,
///     // l'envoi à Neon se fait seul en arrière-plan.
///     await GestionDb.produits.vendables();
///     await GestionDb.commandes.creer(serveurUuid, lignes);
class GestionDb {
  static late LocalDb _local;
  static late AuthLocale _auth;
  static late SyncEngine sync;
  static bool _initialise = false;
  static StreamSubscription<List<ConnectivityResult>>? _reseauSub;

  /// Initialise avec NEON_DATABASE_URL (injectée par --dart-define-from-file).
  static Future<void> init([DbConfig? config]) async {
    if (_initialise) return;
    Neon.init(config ?? DbConfig.fromUrl(Env.neonDatabaseUrl)); // Neon = destination de synchro uniquement
    _local = await LocalDb.open();
    sync = SyncEngine(_local, reseauDisponible);
    _auth = AuthLocale(_local);
    _initialise = true;
    sync.programmerPeriodique();
    // Dès que le réseau revient, on envoie ce qui est resté en attente.
    _reseauSub = Connectivity().onConnectivityChanged.listen((r) {
      if (r.isNotEmpty && !r.contains(ConnectivityResult.none)) sync.declencher();
    });
    sync.declencher(); // envoie ce qui serait resté en attente
  }

  // ----- Écrans : local d'abord (SQLite) -----
  static late final produits = LocalProduitRepository(_local, sync);
  static late final numerosReception = LocalNumeroReceptionRepository(_local, sync);
  static late final commandes = LocalCommandeRepository(_local, sync);
  static late final paiements = LocalPaiementRepository(_local, sync);
  static late final messages = LocalMessageTransfertRepository(_local, sync);
  static late final mouvementsStock = LocalMouvementStockRepository(_local, sync);
  static late final sortiesCaisse = LocalSortieCaisseRepository(_local, sync);

  // ----- Restent en ligne uniquement (Neon) : connexion, comptes, audit, sessions -----
  static final utilisateurs = UtilisateurRepository();
  static final audit = AuditRepository();
  static final sessions = SessionRepository();

  /// uuid local d'un utilisateur connecté (les repositories locaux travaillent avec des uuid).
  /// Au tout premier lancement, télécharge les données du serveur si l'utilisateur n'est pas encore connu.
  static Future<String> uuidDe(Utilisateur utilisateur) async {
    final u = await _local.d.utilisateurs.parServerId(utilisateur.id);
    if (u != null) return u.uuid;
    await sync.synchroniser();
    final apres = await _local.d.utilisateurs.parServerId(utilisateur.id);
    return apres?.uuid ??
        (throw ErrNonTrouve(
            'Utilisateur ${utilisateur.identifiant} absent des données locales : connectez-vous une fois en ligne.'));
  }

  /// true si l'appareil a une connexion Internet active.
  static Future<bool> reseauDisponible() => AuthLocale.reseauDisponible();

  /// Connexion, EN LIGNE ou HORS-LIGNE.
  ///  - En ligne : le mot de passe est vérifié sur Neon, puis son empreinte est mémorisée sur le téléphone.
  ///  - Sans Internet (ou Neon injoignable) : vérifié avec l'empreinte mémorisée lors d'une connexion en ligne.
  /// Lève ErrAuthentification si les identifiants sont refusés.
  static Future<Utilisateur> connecter(String identifiant, String motDePasse) async {
    if (await reseauDisponible()) {
      try {
        final user = await utilisateurs.authentifier(identifiant, motDePasse);
        await _auth.memoriser(user, await uuidDe(user), motDePasse);
        return user;
      } on ErrConnexion {
        // Neon injoignable : on bascule sur la vérification locale
      } on ErrAuthentification catch (e) {
        if (e.message.startsWith('Compte')) await _auth.bloquer(identifiant); // bloqué ou désactivé côté serveur
        rethrow;
      }
    }
    return _auth.verifier(identifiant, motDePasse);
  }

  /// Mode test hors-ligne : un utilisateur actif de ce rôle parmi ceux déjà téléchargés.
  static Future<Utilisateur?> utilisateurLocalDeTest(DbRole role) => _auth.utilisateurLocal(role);

  /// Synchronisation immédiate (à appeler après la connexion, ou depuis un bouton « actualiser »).
  static Future<bool> synchroniserMaintenant() => sync.synchroniser();

  /// Test de connexion : true si Neon répond.
  static Future<bool> ping() async {
    try {
      await Neon.read((s) => s.execute('SELECT 1'));
      return true;
    } catch (_) {
      return false;
    }
  }
}
