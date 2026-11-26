import 'dart:async';
import 'dart:io';

import 'package:postgres/postgres.dart' as pg;

import 'db_config.dart';
import 'exceptions.dart';

/// Transforme les erreurs du pilote PostgreSQL en [GestionException].
GestionException mapError(Object e) {
  if (e is GestionException) return e;
  if (e is pg.ServerException) {
    final msg = e.message;
    switch (e.code) {
      case '23505':
        return ErrConflit('Cette valeur existe déjà : $msg', e);
      case '23503':
        return ErrValidation('Référence invalide (clé étrangère) : $msg', e);
      case '23502':
      case '23514':
        return ErrValidation('Donnée refusée par la base : $msg', e);
    }
    return ErrConnexion('Erreur base de données : $msg', e);
  }
  if (e is TimeoutException || e is SocketException || e is HandshakeException) {
    return ErrConnexion('Erreur base de données : connexion impossible ($e)', e);
  }
  return ErrConnexion('Erreur base de données : $e', e);
}

/// Remplace chaque `?` par $1, $2... (le SQL est écrit comme dans la version Kotlin).
String _bind(String sql) {
  var i = 0;
  return sql.replaceAllMapped('?', (_) => '\$${++i}');
}

/// Raccourcis SQL, équivalents de queryList / queryOne / execute du module Kotlin.
extension SqlX on pg.Session {
  Future<List<Map<String, dynamic>>> queryList(String sql, [List<Object?> p = const []]) async {
    final r = await execute(_bind(sql), parameters: p);
    return [for (final row in r) row.toColumnMap()];
  }

  Future<Map<String, dynamic>?> queryOne(String sql, [List<Object?> p = const []]) async {
    final l = await queryList(sql, p);
    return l.isEmpty ? null : l.first;
  }

  /// Retourne le nombre de lignes modifiées.
  Future<int> run(String sql, [List<Object?> p = const []]) async =>
      (await execute(_bind(sql), parameters: p)).affectedRows;
}

/// Point d'accès unique à Neon. Une connexion est ouverte par opération (comme la version Kotlin).
class Neon {
  static DbConfig? _config;

  static void init(DbConfig config) => _config = config;

  static Future<pg.Connection> _open() {
    final c = _config ??
        (throw const ErrConnexion("Base non initialisée : appelle GestionDb.init() au démarrage de l'app."));
    return pg.Connection.open(
      pg.Endpoint(host: c.host, database: c.database, username: c.user, password: c.password, port: c.port),
      settings: pg.ConnectionSettings(
        sslMode: c.sslMode == 'disable' ? pg.SslMode.disable : pg.SslMode.require,
        connectTimeout: const Duration(seconds: 15),
        queryTimeout: const Duration(seconds: 30),
        // Mode « simple » : pas de requêtes préparées, compatible avec le pooler Neon (pgbouncer).
        queryMode: pg.QueryMode.simple,
        applicationName: 'gestion-flutter',
        timeZone: 'UTC',
      ),
    );
  }

  /// Lecture simple (auto-commit).
  static Future<T> read<T>(Future<T> Function(pg.Session s) block) async {
    try {
      final c = await _open();
      try {
        return await block(c);
      } finally {
        await c.close();
      }
    } catch (e) {
      throw mapError(e);
    }
  }

  /// Transaction : commit si tout passe, rollback si une exception est levée.
  static Future<T> transaction<T>(Future<T> Function(pg.Session s) block) async {
    try {
      final c = await _open();
      try {
        return await c.runTx((tx) => block(tx));
      } finally {
        await c.close();
      }
    } catch (e) {
      throw mapError(e);
    }
  }
}
