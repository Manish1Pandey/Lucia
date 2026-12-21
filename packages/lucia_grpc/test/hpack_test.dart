import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/src/h2/hpack.dart';

Uint8List hex(String s) {
  final clean = s.replaceAll(RegExp(r'\s'), '');
  return Uint8List.fromList([
    for (var i = 0; i < clean.length; i += 2)
      int.parse(clean.substring(i, i + 2), radix: 16),
  ]);
}

String toHex(Uint8List b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

List<(String, String)> decode(HpackDecoder d, String block) {
  final out = <(String, String)>[];
  d.decode(hex(block), (n, v) => out.add((n, v)));
  return out;
}

void main() {
  group('C.1 integers', () {
    test('C.1.1 10 with a 5-bit prefix', () {
      final b = HpackBuffer()..addInt(10, 5, 0);
      expect(toHex(b.bytes), '0a');
    });
    test('C.1.2 1337 with a 5-bit prefix', () {
      final b = HpackBuffer()..addInt(1337, 5, 0);
      expect(toHex(b.bytes), '1f9a0a');
    });
    test('C.1.3 42 at an octet boundary', () {
      final b = HpackBuffer()..addInt(42, 8, 0);
      expect(toHex(b.bytes), '2a');
    });
  });

  group('C.2 header fields', () {
    test('C.2.1 literal with indexing', () {
      final d = HpackDecoder();
      expect(
        decode(
          d,
          '400a 6375 7374 6f6d 2d6b 6579 0d63 7573 746f 6d2d 6865 6164 6572',
        ),
        [('custom-key', 'custom-header')],
      );
      expect(d.dynamicTable, [('custom-key', 'custom-header')]);
      expect(d.tableSize, 55);
    });
    test('C.2.2 literal without indexing', () {
      final d = HpackDecoder();
      expect(decode(d, '040c 2f73 616d 706c 652f 7061 7468'), [
        (':path', '/sample/path'),
      ]);
      expect(d.dynamicTable, isEmpty);
    });
    test('C.2.3 never indexed', () {
      final d = HpackDecoder();
      expect(decode(d, '1008 7061 7373 776f 7264 0673 6563 7265 74'), [
        ('password', 'secret'),
      ]);
      expect(d.dynamicTable, isEmpty);
    });
    test('C.2.4 indexed', () {
      final d = HpackDecoder();
      expect(decode(d, '82'), [(':method', 'GET')]);
      expect(d.dynamicTable, isEmpty);
    });
  });

  const req1 = [
    (':method', 'GET'),
    (':scheme', 'http'),
    (':path', '/'),
    (':authority', 'www.example.com'),
  ];
  const req2 = [...req1, ('cache-control', 'no-cache')];
  const req3 = [
    (':method', 'GET'),
    (':scheme', 'https'),
    (':path', '/index.html'),
    (':authority', 'www.example.com'),
    ('custom-key', 'custom-value'),
  ];

  test('C.3 requests without Huffman', () {
    final d = HpackDecoder();
    expect(
      decode(d, '8286 8441 0f77 7777 2e65 7861 6d70 6c65 2e63 6f6d'),
      req1,
    );
    expect(d.dynamicTable, [(':authority', 'www.example.com')]);
    expect(d.tableSize, 57);
    expect(decode(d, '8286 84be 5808 6e6f 2d63 6163 6865'), req2);
    expect(d.dynamicTable, [
      ('cache-control', 'no-cache'),
      (':authority', 'www.example.com'),
    ]);
    expect(d.tableSize, 110);
    expect(
      decode(
        d,
        '8287 85bf 400a 6375 7374 6f6d 2d6b 6579 0c63 7573 746f 6d2d 7661 6c75 65',
      ),
      req3,
    );
    expect(d.dynamicTable, [
      ('custom-key', 'custom-value'),
      ('cache-control', 'no-cache'),
      (':authority', 'www.example.com'),
    ]);
    expect(d.tableSize, 164);
  });

  const c4 = [
    '8286 8441 8cf1 e3c2 e5f2 3a6b a0ab 90f4 ff',
    '8286 84be 5886 a8eb 1064 9cbf',
    '8287 85bf 4088 25a8 49e9 5ba9 7d7f 8925 a849 e95b b8e8 b4bf',
  ];

  test('C.4 requests with Huffman: decode', () {
    final d = HpackDecoder();
    expect(decode(d, c4[0]), req1);
    expect(decode(d, c4[1]), req2);
    expect(decode(d, c4[2]), req3);
    expect(d.tableSize, 164);
  });

  test('C.4 requests with Huffman: the encoder writes the same bytes', () {
    final e = HpackEncoder();
    final out = HpackBuffer();
    for (final (i, headers) in [req1, req2, req3].indexed) {
      out.clear();
      e.encode(headers, out);
      expect(
        toHex(out.bytes),
        c4[i].replaceAll(' ', ''),
        reason: 'C.4.${i + 1}',
      );
    }
    expect(e.tableSize, 164);
  });

  const resp1 = [
    (':status', '302'),
    ('cache-control', 'private'),
    ('date', 'Mon, 21 Oct 2013 20:13:21 GMT'),
    ('location', 'https://www.example.com'),
  ];
  const resp2 = [
    (':status', '307'),
    ('cache-control', 'private'),
    ('date', 'Mon, 21 Oct 2013 20:13:21 GMT'),
    ('location', 'https://www.example.com'),
  ];
  const resp3 = [
    (':status', '200'),
    ('cache-control', 'private'),
    ('date', 'Mon, 21 Oct 2013 20:13:22 GMT'),
    ('location', 'https://www.example.com'),
    ('content-encoding', 'gzip'),
    ('set-cookie', 'foo=ASDJKHQKBZXOQWEOPIUAXQWEOIU; max-age=3600; version=1'),
  ];

  void checkResponseTables(HpackDecoder d, int step) {
    switch (step) {
      case 1:
        expect(d.dynamicTable, [
          ('location', 'https://www.example.com'),
          ('date', 'Mon, 21 Oct 2013 20:13:21 GMT'),
          ('cache-control', 'private'),
          (':status', '302'),
        ]);
        expect(d.tableSize, 222);
      case 2:
        expect(d.dynamicTable, [
          (':status', '307'),
          ('location', 'https://www.example.com'),
          ('date', 'Mon, 21 Oct 2013 20:13:21 GMT'),
          ('cache-control', 'private'),
        ]);
        expect(d.tableSize, 222);
      case 3:
        expect(d.dynamicTable, [
          (
            'set-cookie',
            'foo=ASDJKHQKBZXOQWEOPIUAXQWEOIU; max-age=3600; version=1',
          ),
          ('content-encoding', 'gzip'),
          ('date', 'Mon, 21 Oct 2013 20:13:22 GMT'),
        ]);
        expect(d.tableSize, 215);
    }
  }

  test('C.5 responses without Huffman, with eviction', () {
    final d = HpackDecoder(maxTableSize: 256);
    // The table limit starts at 4096; the RFC example runs at 256, as if
    // a size update had been received first.
    decode(d, '3fe101');
    expect(d.tableSizeLimit, 256);
    expect(
      decode(
        d,
        '4803 3330 3258 0770 7269 7661 7465 611d 4d6f 6e2c 2032 3120 4f63 7420 3230 3133 '
        '2032 303a 3133 3a32 3120 474d 546e 1768 7474 7073 3a2f 2f77 7777 2e65 7861 6d70 '
        '6c65 2e63 6f6d',
      ),
      resp1,
    );
    checkResponseTables(d, 1);
    expect(decode(d, '4803 3330 37c1 c0bf'), resp2);
    checkResponseTables(d, 2);
    expect(
      decode(
        d,
        '88c1 611d 4d6f 6e2c 2032 3120 4f63 7420 3230 3133 2032 303a 3133 3a32 3220 474d '
        '54c0 5a04 677a 6970 7738 666f 6f3d 4153 444a 4b48 514b 425a 584f 5157 454f 5049 '
        '5541 5851 5745 4f49 553b 206d 6178 2d61 6765 3d33 3630 303b 2076 6572 7369 6f6e 3d31',
      ),
      resp3,
    );
    checkResponseTables(d, 3);
  });

  const c6 = [
    '4882 6402 5885 aec3 771a 4b61 96d0 7abe 9410 54d4 44a8 2005 9504 0b81 66e0 82a6 '
        '2d1b ff6e 919d 29ad 1718 63c7 8f0b 97c8 e9ae 82ae 43d3',
    '4883 640e ffc1 c0bf',
    '88c1 6196 d07a be94 1054 d444 a820 0595 040b 8166 e084 a62d 1bff c05a 839b d9ab '
        '77ad 94e7 821d d7f2 e6c7 b335 dfdf cd5b 3960 d5af 2708 7f36 72c1 ab27 0fb5 291f '
        '9587 3160 65c0 03ed 4ee5 b106 3d50 07',
  ];

  test('C.6 responses with Huffman, with eviction', () {
    final d = HpackDecoder(maxTableSize: 256);
    decode(d, '3fe101');
    expect(decode(d, c6[0]), resp1);
    checkResponseTables(d, 1);
    expect(decode(d, c6[1]), resp2);
    checkResponseTables(d, 2);
    expect(decode(d, c6[2]), resp3);
    checkResponseTables(d, 3);
  });

  test(
    'C.6 through the encoder at 256 bytes: same bytes after the size update',
    () {
      final e = HpackEncoder()..setMaxTableSize(256);
      final d = HpackDecoder(maxTableSize: 4096);
      final out = HpackBuffer();
      for (final (i, headers) in [resp1, resp2, resp3].indexed) {
        out.clear();
        e.encode(headers, out);
        var bytes = toHex(out.bytes);
        if (i == 0) {
          expect(bytes.substring(0, 6), '3fe101');
          bytes = bytes.substring(6);
        }
        expect(bytes, c6[i].replaceAll(' ', ''), reason: 'C.6.${i + 1}');
        final seen = <(String, String)>[];
        d.decode(out.bytes, (n, v) => seen.add((n, v)));
        expect(seen, headers);
      }
    },
  );

  group('Huffman', () {
    test('every byte value round-trips', () {
      final all = String.fromCharCodes(List.generate(256, (i) => i));
      final b = HpackBuffer();
      huffmanEncode(all, b);
      expect(b.length, huffmanLength(all));
      expect(huffmanDecode(b.bytes, 0, b.length), all);
    });

    test('padding longer than 7 bits is an error', () {
      // 'a' (00011) then 11 bits of ones.
      expect(
        () => huffmanDecode(hex('1fff'), 0, 2),
        throwsA(isA<HpackError>()),
      );
    });

    test('padding that is not all ones is an error', () {
      // 'a' = 00011 then 000 padding.
      expect(() => huffmanDecode(hex('18'), 0, 1), throwsA(isA<HpackError>()));
    });

    test('EOS inside a string is an error', () {
      expect(
        () => huffmanDecode(hex('ffffffff'), 0, 4),
        throwsA(isA<HpackError>()),
      );
    });
  });

  group('decoder errors', () {
    test('index 0', () {
      expect(() => decode(HpackDecoder(), '80'), throwsA(isA<HpackError>()));
    });
    test('index past the tables', () {
      expect(() => decode(HpackDecoder(), 'be'), throwsA(isA<HpackError>()));
    });
    test('table size above the limit', () {
      expect(
        () => decode(HpackDecoder(maxTableSize: 100), '3fe101'),
        throwsA(isA<HpackError>()),
      );
    });
    test('size update after a field', () {
      expect(() => decode(HpackDecoder(), '8220'), throwsA(isA<HpackError>()));
    });
    test('string cut off', () {
      expect(
        () => decode(HpackDecoder(), '400a6375'),
        throwsA(isA<HpackError>()),
      );
    });
    test('integer too large', () {
      expect(
        () => decode(HpackDecoder(), '1fffffffffff7f'),
        throwsA(isA<HpackError>()),
      );
    });
    test('an entry larger than the table empties it', () {
      final d = HpackDecoder();
      decode(
        d,
        '400a 6375 7374 6f6d 2d6b 6579 0d63 7573 746f 6d2d 6865 6164 6572',
      );
      decode(d, '3f11'); // size 48: the 55-byte entry goes
      expect(d.dynamicTable, isEmpty);
    });
  });

  test('encoder: secrets are never indexed, grpc-timeout not indexed', () {
    final e = HpackEncoder();
    final out = HpackBuffer();
    e.encode(
      [('authorization', 'Bearer x'), ('grpc-timeout', '100m'), ('x-a', 'b')],
      out,
      sensitive: (n) => n == 'authorization',
    );
    expect(out.bytes[0] & 0xf0, 0x10);
    expect(e.dynamicTable, [('x-a', 'b')]);
    final d = HpackDecoder();
    final seen = <(String, String)>[];
    d.decode(out.bytes, (n, v) => seen.add((n, v)));
    expect(seen, [
      ('authorization', 'Bearer x'),
      ('grpc-timeout', '100m'),
      ('x-a', 'b'),
    ]);
    // Same block again: the indexed header is one byte now.
    out.clear();
    e.encode([('x-a', 'b')], out);
    expect(out.length, 1);
  });

  test('encoder: many headers evict, and the decoder stays in step', () {
    final e = HpackEncoder();
    final d = HpackDecoder();
    final out = HpackBuffer();
    for (var round = 0; round < 50; round++) {
      final headers = [
        for (var i = 0; i < 20; i++)
          ('x-key-$i', 'value-$round-$i-${'v' * (round % 7)}'),
      ];
      out.clear();
      e.encode(headers, out);
      final seen = <(String, String)>[];
      d.decode(out.bytes, (n, v) => seen.add((n, v)));
      expect(seen, headers);
      expect(d.tableSize, e.tableSize);
      expect(e.tableSize, lessThanOrEqualTo(4096));
    }
  });

  test('encoder: a smaller table then a larger one sends both updates', () {
    final e = HpackEncoder();
    final out = HpackBuffer();
    e.encode([('x-a', 'b')], out);
    e
      ..setMaxTableSize(0)
      ..setMaxTableSize(1024);
    out.clear();
    e.encode([('x-a', 'b')], out);
    expect(toHex(out.bytes).substring(0, 2), '20'); // size 0 first
    final d = HpackDecoder();
    final seen = <(String, String)>[];
    d.decode(hex('4003782d6101 62'.replaceAll(' ', '')), (n, v) {});
    d.decode(out.bytes, (n, v) => seen.add((n, v)));
    expect(seen, [('x-a', 'b')]);
  });
}
