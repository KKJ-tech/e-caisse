import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Hachage PBKDF2-HMAC-SHA256.
/// Format stocké : pbkdf2_sha256$iterations$sel$hash (base64) — identique à la version Kotlin,
/// donc les mots de passe déjà enregistrés dans Neon restent valides.
class PasswordHasher {
  static const _iterations = 120000;
  static const _keyBits = 256;

  static Future<String> hash(String password) async {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final h = await _derive(password, salt, _iterations);
    return 'pbkdf2_sha256\$$_iterations\$${base64.encode(salt)}\$${base64.encode(h)}';
  }

  static Future<bool> verify(String password, String stored) async {
    final parts = stored.split(r'$');
    if (parts.length != 4 || parts[0] != 'pbkdf2_sha256') return false;
    final iterations = int.tryParse(parts[1]);
    if (iterations == null) return false;
    final expected = base64.decode(parts[3]);
    final actual = await _derive(password, base64.decode(parts[2]), iterations);
    if (expected.length != actual.length) return false;
    var diff = 0; // comparaison en temps constant
    for (var i = 0; i < expected.length; i++) {
      diff |= expected[i] ^ actual[i];
    }
    return diff == 0;
  }

  static Future<List<int>> _derive(String password, List<int> salt, int iterations) async {
    final pbkdf2 = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: _keyBits);
    final key = await pbkdf2.deriveKeyFromPassword(password: password, nonce: salt);
    return key.extractBytes();
  }
}
