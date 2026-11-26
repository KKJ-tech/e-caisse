import 'exceptions.dart';

/// Paramètres de connexion PostgreSQL (Neon).
class DbConfig {
  final String host;
  final String database;
  final String user;
  final String password;
  final int port;
  final String sslMode;

  const DbConfig({
    required this.host,
    required this.database,
    required this.user,
    required this.password,
    this.port = 5432,
    this.sslMode = 'require',
  });

  /// Parse une URL du type postgresql://user:pass@host/db?sslmode=require
  factory DbConfig.fromUrl(String url) {
    if (url.trim().isEmpty) {
      throw const ErrValidation(
          "NEON_DATABASE_URL est vide : lancez l'app avec --dart-define-from-file=env.json (voir README).");
    }
    final uri = Uri.parse(url.trim());
    final info = uri.userInfo;
    final i = info.indexOf(':');
    final user = Uri.decodeComponent(i < 0 ? info : info.substring(0, i));
    final pass = Uri.decodeComponent(i < 0 ? '' : info.substring(i + 1));
    return DbConfig(
      host: uri.host,
      database: uri.path.startsWith('/') ? uri.path.substring(1) : uri.path,
      user: user,
      password: pass,
      port: uri.hasPort && uri.port > 0 ? uri.port : 5432,
      sslMode: uri.queryParameters['sslmode'] ?? 'require',
      // `channel_binding=require` est ignoré : le pilote Dart ne l'utilise pas (Neon l'accepte).
    );
  }
}
