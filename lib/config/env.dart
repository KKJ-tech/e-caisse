/// Configuration de l'application.
///
/// L'URL de la base Neon n'est PAS écrite dans le code : elle est injectée au lancement
/// avec `--dart-define-from-file=env.json` (voir README.md).
class Env {
  /// postgresql://utilisateur:motdepasse@hote/base?sslmode=require
  static const neonDatabaseUrl = String.fromEnvironment('NEON_DATABASE_URL');

  /// MODE TEST : comptes de test avec le code « 1234 » (identique à la version Kotlin).
  ///   test@gmail.com → Boss, test.commercial → Commerciale, test.caissier → Caissier, test.gerant → Gérant
  /// ⚠️ METTRE `false` AVANT TOUTE MISE EN PRODUCTION : sinon n'importe qui peut se
  /// connecter en administrateur avec ces identifiants.
  static const testModeEnabled = true;
  static const testMotDePasse = '1234';
}
