import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

final _random = Random.secure();

/// Random bytes, base64url without padding.
String randomToken([int bytes = 32]) => base64Url
    .encode([for (var i = 0; i < bytes; i++) _random.nextInt(256)])
    .replaceAll('=', '');

/// SHA-256 of a token, as stored in the sessions table.
String tokenHash(String token) => sha256.convert(utf8.encode(token)).toString();

/// PBKDF2-HMAC-SHA256, 32-byte key, hex.
String hashPassword(String password, String salt, {required int iterations}) {
  final hmac = Hmac(sha256, utf8.encode(password));
  final block = Uint8List.fromList([...utf8.encode(salt), 0, 0, 0, 1]);
  var u = hmac.convert(block).bytes;
  final out = Uint8List.fromList(u);
  for (var i = 1; i < iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < out.length; j++) {
      out[j] ^= u[j];
    }
  }
  return [for (final b in out) b.toRadixString(16).padLeft(2, '0')].join();
}

/// Compares in time that does not depend on where the strings differ.
bool sameHash(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}
