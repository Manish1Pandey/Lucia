import 'dart:convert';

import 'package:lucia/lucia.dart';

/// TEST-ONLY cipher for the end-to-end app. It is NOT secure: Dart's SDK
/// has no AES and this app adds no packages, so it scrambles with a keyed
/// xorshift stream and a keyed FNV-1a tag. It exists to drive
/// [CipherStorage] on a device: values on disk must not be plain text, a
/// wrong key or a changed value must make [decrypt] throw.
final class TestOnlyCipher implements StorageCipher {
  TestOnlyCipher(this.key);

  final String key;

  int get _seed {
    var h = 0x811c9dc5;
    for (final c in utf8.encode(key)) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h == 0 ? 1 : h;
  }

  List<int> _stream(int length) {
    var x = _seed;
    return [
      for (var i = 0; i < length; i++)
        () {
          x ^= (x << 13) & 0xffffffff;
          x ^= x >> 17;
          x ^= (x << 5) & 0xffffffff;
          return x & 0xff;
        }(),
    ];
  }

  int _tag(List<int> plain) {
    var h = _seed;
    for (final c in plain) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h;
  }

  @override
  String encrypt(String plain) {
    final bytes = utf8.encode(plain);
    final ks = _stream(bytes.length);
    final tag = _tag(bytes);
    return base64.encode([
      for (var i = 0; i < bytes.length; i++) bytes[i] ^ ks[i],
      tag >> 24 & 0xff,
      tag >> 16 & 0xff,
      tag >> 8 & 0xff,
      tag & 0xff,
    ]);
  }

  @override
  String decrypt(String sealed) {
    final all = base64.decode(sealed);
    if (all.length < 4) throw const FormatException('too short');
    final body = all.sublist(0, all.length - 4);
    final ks = _stream(body.length);
    final plain = [for (var i = 0; i < body.length; i++) body[i] ^ ks[i]];
    final t = all.sublist(all.length - 4);
    final tag = t[0] << 24 | t[1] << 16 | t[2] << 8 | t[3];
    if (tag != _tag(plain)) throw const FormatException('wrong key or changed');
    return utf8.decode(plain);
  }
}
