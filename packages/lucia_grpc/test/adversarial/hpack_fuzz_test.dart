// Adversarial HPACK tests: hostile header blocks and a seeded, repeatable
// property-based fuzz of the encoder/decoder round trip.
//
// Seed: set LUCIA_FUZZ_SEED to replay a run; LUCIA_FUZZ_ITER scales it.
@TestOn('vm') // sockets, zlib or dart:io: not on the web
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/src/h2/hpack.dart';

final int seed =
    int.tryParse(Platform.environment['LUCIA_FUZZ_SEED'] ?? '') ?? 20261220;
final int iterations =
    int.tryParse(Platform.environment['LUCIA_FUZZ_ITER'] ?? '') ?? 20000;

Uint8List bytes(List<int> b) => Uint8List.fromList(b);

List<int> _int(int value, int prefixBits, int first) {
  final max = (1 << prefixBits) - 1;
  if (value < max) return [first | value];
  final out = [first | max];
  var v = value - max;
  while (v >= 128) {
    out.add((v & 0x7f) | 0x80);
    v >>= 7;
  }
  return out..add(v);
}

List<(String, String)> decodeAll(HpackDecoder d, List<int> block) {
  final out = <(String, String)>[];
  d.decode(bytes(block), (n, v) => out.add((n, v)));
  return out;
}

/// Runs [body]; it must either succeed or throw [HpackError], nothing else.
void onlyHpackError(void Function() body, String what) {
  try {
    body();
  } on HpackError {
    // expected kind
  } catch (e, s) {
    fail('$what threw ${e.runtimeType} (not HpackError): $e\n$s');
  }
}

void main() {
  group('hostile header blocks', () {
    test('index 0 is an error', () {
      expect(
        () => decodeAll(HpackDecoder(), [0x80]),
        throwsA(isA<HpackError>()),
      );
    });

    test('index past static + dynamic table is an error', () {
      expect(
        () => decodeAll(HpackDecoder(), [0xff, 0x00]), // 127
        throwsA(isA<HpackError>()),
      );
      expect(
        () => decodeAll(HpackDecoder(), [0xbe]), // 62, empty dynamic
        throwsA(isA<HpackError>()),
      );
      // Literal with a name index far out of range.
      expect(
        () => decodeAll(HpackDecoder(), [0x7f, 0xff, 0xff, 0x03, 0x00]),
        throwsA(isA<HpackError>()),
      );
    });

    test('table size update above SETTINGS_HEADER_TABLE_SIZE is an error', () {
      // 0x3f + varint 2^28: a "huge dynamic table size update".
      expect(
        () => decodeAll(HpackDecoder(), [0x3f, 0xe1, 0xff, 0xff, 0x7f]),
        throwsA(isA<HpackError>()),
      );
      expect(
        () => decodeAll(HpackDecoder(maxTableSize: 4096), [
          0x3f,
          0xe2,
          0x1f,
        ]), // 4097
        throwsA(isA<HpackError>()),
      );
    });

    test('table size update after a field is an error', () {
      expect(
        () => decodeAll(HpackDecoder(), [0x82, 0x20]),
        throwsA(isA<HpackError>()),
      );
    });

    test(
      'integer with a never-ending continuation is an error, not a hang',
      () {
        final block = [0x0f, ...List.filled(100000, 0xff)];
        expect(
          () => decodeAll(HpackDecoder(), block),
          throwsA(isA<HpackError>()),
        );
      },
    );

    test('integer overflow attempts stay typed', () {
      for (var n = 1; n < 12; n++) {
        final block = [0x7f, ...List.filled(n, 0xff), 0x7f, 0x00];
        onlyHpackError(() => decodeAll(HpackDecoder(), block), 'varint $n');
      }
    });

    test('string length past the block end is an error', () {
      expect(
        () => decodeAll(HpackDecoder(), [0x00, 0x7f, 0xff, 0xff, 0xff, 0x07]),
        throwsA(isA<HpackError>()),
      );
      expect(
        () => decodeAll(HpackDecoder(), [0x00, 0x05, 0x61]),
        throwsA(isA<HpackError>()),
      );
      // Name ok, value missing.
      expect(
        () => decodeAll(HpackDecoder(), [0x00, 0x01, 0x61]),
        throwsA(isA<HpackError>()),
      );
    });

    test('Huffman: EOS in the data is an error', () {
      // EOS is 30 one-bits; 4 bytes of 0xff contain it.
      expect(
        () => decodeAll(HpackDecoder(), [
          0x00,
          0x01,
          0x61,
          0x84,
          0xff,
          0xff,
          0xff,
          0xff,
        ]),
        throwsA(isA<HpackError>()),
      );
    });

    test('Huffman: padding longer than 7 bits is an error (RFC 7541 5.2)', () {
      // 'a' = 00011 (5 bits). "a" + 11 bits of ones = 2 bytes: 0x1f 0xff.
      expect(
        () => decodeAll(HpackDecoder(), [0x00, 0x01, 0x61, 0x82, 0x1f, 0xff]),
        throwsA(isA<HpackError>()),
      );
      // A whole byte of padding alone.
      expect(
        () => decodeAll(HpackDecoder(), [0x00, 0x01, 0x61, 0x81, 0xff]),
        throwsA(isA<HpackError>()),
      );
    });

    test('Huffman: padding not made of ones is an error', () {
      // 'a' = 00011 then 000 padding.
      expect(
        () => decodeAll(HpackDecoder(), [0x00, 0x01, 0x61, 0x81, 0x18]),
        throwsA(isA<HpackError>()),
      );
    });

    test('Huffman: valid padding still decodes', () {
      // 'a' = 00011 + 111 padding = 0x1f.
      expect(decodeAll(HpackDecoder(), [0x00, 0x01, 0x61, 0x81, 0x1f]), [
        ('a', 'a'),
      ]);
    });

    test('an entry bigger than the table empties it, no error', () {
      final d = HpackDecoder(maxTableSize: 64);
      decodeAll(d, [0x40, 0x01, 0x61, 0x01, 0x62]); // a: b (34 bytes)
      expect(d.dynamicTable.length, 1);
      final big = List.filled(100, 0x78);
      decodeAll(d, [0x40, 0x01, 0x63, 0x64, ...big]);
      expect(d.dynamicTable, isEmpty);
      expect(d.tableSize, 0);
    });

    test('size update to 0 evicts everything; index into it then fails', () {
      final d = HpackDecoder();
      decodeAll(d, [0x40, 0x01, 0x61, 0x01, 0x62]);
      expect(decodeAll(d, [0xbe]), [('a', 'b')]);
      decodeAll(d, [0x20]);
      expect(d.tableSize, 0);
      expect(() => decodeAll(d, [0xbe]), throwsA(isA<HpackError>()));
    });

    test(
      'a table-reference bomb is bounded only by the caller (documents the amplification)',
      () {
        // One 4000-byte entry, referenced 16000 times from a 16 KB block:
        // 64 MB of header data from 16 KB on the wire. The decoder itself
        // has no header-list limit; the connection must enforce
        // MAX_HEADER_LIST_SIZE while decoding (see h2_hostile_test).
        final d = HpackDecoder();
        final value = List.filled(4000, 0x76);
        decodeAll(d, [0x40, 0x01, 0x78, ..._int(value.length, 7, 0), ...value]);
        expect(d.dynamicTable.length, 1);
        var total = 0;
        var count = 0;
        final block = bytes(List.filled(16000, 0xbe));
        d.decode(block, (n, v) {
          total += n.length + v.length + 32;
          count++;
        });
        expect(count, 16000);
        expect(total, greaterThan(64000000));
      },
    );
  });

  group('fuzz (seed $seed)', () {
    test('random bytes never throw anything but HpackError', () {
      final r = Random(seed);
      for (var i = 0; i < iterations; i++) {
        final len = r.nextInt(64);
        final block = List<int>.generate(len, (_) => r.nextInt(256));
        final d = HpackDecoder(maxTableSize: [0, 64, 4096][r.nextInt(3)]);
        onlyHpackError(() => decodeAll(d, block), 'iteration $i block $block');
        // The table invariant holds after any input.
        expect(d.tableSize <= d.tableSizeLimit, isTrue, reason: 'iteration $i');
      }
    });

    test('mutated valid blocks never throw anything but HpackError', () {
      final r = Random(seed + 1);
      for (var i = 0; i < iterations ~/ 4; i++) {
        final enc = HpackEncoder();
        final out = HpackBuffer();
        enc.encode(_randomHeaders(r), out);
        final block = out.bytes.toList();
        if (block.isEmpty) continue;
        final flips = 1 + r.nextInt(4);
        for (var f = 0; f < flips; f++) {
          final at = r.nextInt(block.length);
          switch (r.nextInt(3)) {
            case 0:
              block[at] = r.nextInt(256);
            case 1:
              block.removeAt(at);
            case _:
              block.insert(at, r.nextInt(256));
          }
          if (block.isEmpty) break;
        }
        onlyHpackError(() => decodeAll(HpackDecoder(), block), 'mutation $i');
      }
    });

    test('encode -> decode round trip over a long-lived connection pair', () {
      final r = Random(seed + 2);
      for (var conn = 0; conn < 40; conn++) {
        final enc = HpackEncoder();
        final dec = HpackDecoder();
        final out = HpackBuffer();
        for (var i = 0; i < iterations ~/ 40; i++) {
          if (r.nextInt(50) == 0) {
            // Peer changes SETTINGS_HEADER_TABLE_SIZE.
            enc.setMaxTableSize([0, 100, 256, 4096, 65536][r.nextInt(5)]);
          }
          final headers = _randomHeaders(r);
          out.clear();
          enc.encode(
            headers,
            out,
            sensitive: (n) => n == 'authorization' || n.endsWith('-bin'),
          );
          final got = decodeAll(dec, out.bytes);
          expect(got, headers, reason: 'conn $conn block $i');
          // Both sides agree on the dynamic table.
          expect(
            dec.dynamicTable,
            enc.dynamicTable,
            reason: 'conn $conn block $i',
          );
          expect(dec.tableSize, enc.tableSize);
        }
      }
    });

    test('Huffman round trip for every byte and random strings', () {
      final r = Random(seed + 3);
      for (var b = 0; b < 256; b++) {
        final s = String.fromCharCodes(List.filled(1 + r.nextInt(20), b));
        final buf = HpackBuffer();
        huffmanEncode(s, buf);
        expect(buf.length, huffmanLength(s));
        expect(huffmanDecode(buf.bytes, 0, buf.length), s, reason: 'byte $b');
      }
      for (var i = 0; i < iterations ~/ 4; i++) {
        final s = String.fromCharCodes(
          List.generate(r.nextInt(300), (_) => r.nextInt(256)),
        );
        final buf = HpackBuffer();
        huffmanEncode(s, buf);
        expect(huffmanDecode(buf.bytes, 0, buf.length), s);
      }
    });

    test('random bytes as Huffman never throw anything but HpackError', () {
      final r = Random(seed + 4);
      for (var i = 0; i < iterations; i++) {
        final data = bytes(List.generate(r.nextInt(40), (_) => r.nextInt(256)));
        onlyHpackError(() => huffmanDecode(data, 0, data.length), 'huffman $i');
      }
    });
  });
}

const _names = [
  ':status',
  'content-type',
  'grpc-status',
  'grpc-message',
  'grpc-encoding',
  'authorization',
  'x-trace-bin',
  'user-agent',
  'te',
  'grpc-timeout',
  'x-a',
  'x-request-id',
  'cookie',
];

List<(String, String)> _randomHeaders(Random r) {
  final n = r.nextInt(8);
  return [
    for (var i = 0; i < n; i++)
      (
        r.nextInt(5) == 0
            ? 'x-${String.fromCharCodes(List.generate(1 + r.nextInt(10), (_) => 97 + r.nextInt(26)))}'
            : _names[r.nextInt(_names.length)],
        // Latin-1 values (the wire is octets); long ones sometimes.
        String.fromCharCodes(
          List.generate(
            r.nextInt(10) == 0 ? 200 + r.nextInt(400) : r.nextInt(30),
            (_) => r.nextInt(3) == 0 ? r.nextInt(256) : 32 + r.nextInt(95),
          ),
        ),
      ),
  ];
}
