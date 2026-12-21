// Lucia's one-pass JSON decoder (json_fast.dart) against the SDK's fused
// utf8+json decoder: the same value for every input the fast path takes,
// and a hand-back (so the SDK decides) for everything else.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_net/src/json_decode_io.dart';
import 'package:lucia_net/src/json_fast.dart';

final _sdk = utf8.decoder.fuse(const JsonDecoder());

/// Deep equality that also tells int from double and -0.0 from 0.0, and
/// checks map types and key order.
void _same(Object? a, Object? b, String path) {
  if (a is Map) {
    expect(b, isA<Map<String, dynamic>>(), reason: path);
    expect(a, isA<Map<String, dynamic>>(), reason: path);
    final bm = b! as Map;
    expect(a.keys.toList(), bm.keys.toList(), reason: path);
    for (final k in a.keys) {
      _same(a[k], bm[k], '$path.$k');
    }
  } else if (a is List) {
    expect(b, isA<List<dynamic>>(), reason: path);
    final bl = b! as List;
    expect(bl.length, a.length, reason: path);
    for (var i = 0; i < a.length; i++) {
      _same(a[i], bl[i], '$path[$i]');
    }
  } else if (a is double) {
    expect(b, isA<double>(), reason: path);
    final bd = b! as double;
    if (a.isNaN) {
      expect(bd.isNaN, isTrue, reason: path);
    } else {
      expect(bd, a, reason: path);
      expect(bd.isNegative, a.isNegative, reason: path);
    }
  } else {
    expect(b.runtimeType, a.runtimeType, reason: path);
    expect(b, a, reason: path);
  }
}

/// [text] decodes to the SDK's value, or the fast path hands it back and
/// [decodeUtf8Json] gives the SDK's value or error.
void _check(List<int> raw, {bool mustBeFast = false}) {
  final bytes = Uint8List.fromList(raw);
  Object? expected;
  Object? sdkError;
  try {
    expected = _sdk.convert(bytes);
  } catch (e) {
    sdkError = e;
  }
  final fast = fastJsonDecode(bytes);
  if (identical(fast, jsonFallback)) {
    expect(
      mustBeFast,
      isFalse,
      reason: 'handed back: ${utf8.decode(raw, allowMalformed: true)}',
    );
  } else {
    expect(sdkError, isNull, reason: 'fast path took invalid input: $raw');
    _same(expected, fast, r'$');
  }
  if (sdkError != null) {
    final type = sdkError.runtimeType;
    expect(
      () => decodeUtf8Json(bytes),
      throwsA(predicate((Object e) => e.runtimeType == type)),
    );
  } else {
    _same(expected, decodeUtf8Json(bytes), r'$');
  }
}

void _text(String s, {bool mustBeFast = false}) =>
    _check(utf8.encode(s), mustBeFast: mustBeFast);

void main() {
  test('values the fast path takes match the SDK', () {
    for (final s in [
      '{}',
      '[]',
      ' \t\r\n[ 1 , 2 ]\n',
      '{"a":1,"b":[true,false,null],"c":{"d":"e"}}',
      '{"a":1,"a":2,"b":3}',
      '"plain"',
      '0',
      '-1',
      '123456789012345678',
      '-123456789012345678',
      '1.5',
      '-0.0',
      '1e3',
      '1E-3',
      '2.5e+10',
      '1e400',
      '0.1',
      '3.141592653589793',
      '4.9e-324',
      '"esc \\" \\\\ \\/ \\b \\f \\n \\r \\t \\u0041 \\u00e9"',
      '"pair \\uD83D\\uDE00 lone \\uD800 end"',
      '"utf8 é ü 中文 😀"',
      '{"é":"key","中":1}',
      '"\u007f"',
      '[[[[[]]]]]',
    ]) {
      _text(s, mustBeFast: true);
    }
  });

  test('inputs handed back to the SDK', () {
    for (final s in [
      '',
      ' ',
      '-0',
      '1234567890123456789',
      '99999999999999999999',
      '[1,]',
      '{"a":1,}',
      '{"a" 1}',
      '[1 2]',
      '01',
      '1.',
      '.5',
      '+1',
      '1e',
      '-',
      'tru',
      'nul',
      'true false',
      '"unterminated',
      '"bad \\x escape"',
      '"bad \\u12G4"',
      '"tab\tinside"',
      '{"a":1}}',
      '[' * 600 + ']' * 600,
      '﻿[1]',
      '"﻿x"',
    ]) {
      _text(s);
    }
    // Malformed UTF-8: overlong, encoded surrogate, past U+10FFFF, cut.
    for (final raw in [
      [0x22, 0xc0, 0xaf, 0x22],
      [0x22, 0xed, 0xa0, 0x80, 0x22],
      [0x22, 0xf4, 0x90, 0x80, 0x80, 0x22],
      [0x22, 0xe4, 0xb8, 0x22],
      [0x22, 0x80, 0x22],
      [0x22, 0xff, 0x22],
    ]) {
      _check(raw);
    }
  });

  test('random documents match the SDK', () {
    final random = Random(7);
    String str() {
      const pool = [
        'a',
        'Z',
        ' ',
        '"',
        r'\',
        '/',
        '\n',
        '\t',
        'é',
        '中',
        '😀',
        '\u0001',
        '\ud800',
      ];
      final b = StringBuffer();
      for (var i = random.nextInt(8); i > 0; i--) {
        b.write(pool[random.nextInt(pool.length)]);
      }
      return b.toString();
    }

    Object? gen(int depth) {
      switch (random.nextInt(depth > 4 ? 6 : 8)) {
        case 0:
          return null;
        case 1:
          return random.nextBool();
        case 2:
          return random.nextInt(1 << 32) - (1 << 31);
        case 3:
          return (random.nextDouble() - 0.5) * pow(10, random.nextInt(40) - 20);
        case 4:
          return str();
        case 5:
          return ['k', 'name', 'id', str()][random.nextInt(4)];
        case 6:
          return [for (var i = random.nextInt(5); i > 0; i--) gen(depth + 1)];
        default:
          return {
            for (var i = random.nextInt(5); i > 0; i--)
              ['id', 'name', 'tags', str()][random.nextInt(4)]: gen(depth + 1),
          };
      }
    }

    for (var n = 0; n < 3000; n++) {
      _text(jsonEncode(gen(0)));
    }
    // Number spellings jsonEncode never writes.
    for (var n = 0; n < 3000; n++) {
      final mantissa =
          '${random.nextInt(1000000)}.${random.nextInt(1000000).toString().padLeft(6, '0')}';
      final exp = random.nextBool() ? 'e${random.nextInt(700) - 350}' : '';
      _text('[$mantissa$exp, -$mantissa$exp]');
    }
  });

  test('numbers on and off the exact fast path match the SDK', () {
    final random = Random(11);
    for (var n = 0; n < 20000; n++) {
      final intDigits = random.nextInt(9);
      final fracDigits = random.nextInt(10);
      final b = StringBuffer(random.nextBool() ? '-' : '');
      b.write(intDigits == 0 ? '0' : '${1 + random.nextInt(9)}');
      for (var i = 1; i < intDigits; i++) {
        b.write(random.nextInt(10));
      }
      if (fracDigits > 0) {
        b.write('.');
        for (var i = 0; i < fracDigits; i++) {
          b.write(random.nextInt(10));
        }
      }
      if (random.nextInt(3) == 0) {
        b.write(random.nextBool() ? 'e' : 'E');
        b.write(['', '+', '-'][random.nextInt(3)]);
        b.write(random.nextInt(30));
      }
      _text('[$b]');
    }
    for (final s in [
      '0.1',
      '0.2',
      '0.3',
      '123456789012345.6',
      '9007199254740993.0',
      '1e22',
      '1e23',
      '1.7976931348623157e308',
      '2.2250738585072014e-308',
      '0.000000000000000000001',
      '-0e5',
      '0.0',
    ]) {
      _text('[$s]', mustBeFast: true);
    }
  });

  test('many objects with the same keys', () {
    final doc = jsonEncode([
      for (var i = 0; i < 2000; i++)
        {
          'id': i,
          'name': 'User $i',
          'score': i * 1.25,
          'tags': ['t${i % 7}', 'member'],
          'address': {'city': 'City ${i % 100}', 'zip': '${10000 + i}'},
        },
    ]);
    _text(doc, mustBeFast: true);
  });

  group('JsonElementReader', () {
    /// Reads [text] in views growing by [step] bytes, then whole; returns
    /// the elements, or null when [JsonElementReader.finish] said no.
    (List<Object?>, bool) readIn(Uint8List bytes, int step) {
      final got = <Object?>[];
      final reader = JsonElementReader(bytes.length, got.add);
      for (var end = step; end < bytes.length; end += step) {
        reader.read(Uint8List.sublistView(bytes, 0, end));
      }
      final ok = reader.finish(bytes);
      expect(reader.count, got.length);
      return (got, ok);
    }

    test('arrays split anywhere give the SDK elements', () {
      final random = Random(3);
      final docs = <String>[
        '[]',
        ' [ ] ',
        '[1]',
        '[1,2.5,-3e2,true,false,null,"x"]',
        '[-0.5, 0.25, 12345678901234, 1e-7, "a\\"b", "\u00e9😀"]',
        jsonEncode([
          for (var i = 0; i < 300; i++)
            {
              'id': i * 7919,
              'name': 'ü€😀 $i',
              'x': i / 3,
              'ok': i.isOdd,
              'tags': ['a', 'b$i'],
              'n': {'m': null},
            },
        ]),
        jsonEncode([
          for (var i = 0; i < 200; i++) random.nextDouble() * 1e6 - 5e5,
        ]),
      ];
      for (final doc in docs) {
        final bytes = utf8.encode(doc);
        final expected = _sdk.convert(bytes)! as List;
        for (final step in [1, 2, 3, 7, 64, 1000]) {
          final (got, ok) = readIn(bytes, step);
          expect(ok, isTrue, reason: '$doc / $step');
          _same(expected, got, r'$');
        }
      }
    });

    test('what the fast path does not take: false, and the elements so far '
        'are the SDK ones', () {
      for (final doc in [
        '{"a":1}',
        '"x"',
        '1',
        '',
        '[1,2',
        '[1,2,]',
        '[1] x',
        '[1,-0,3]',
        '[1,12345678901234567890,3]',
        '﻿[1]',
        '[1,{"a":1}}',
      ]) {
        final bytes = utf8.encode(doc);
        for (final step in [1, 2, 5]) {
          final (got, ok) = readIn(bytes, step);
          expect(ok, isFalse, reason: doc);
          Object? sdk;
          try {
            sdk = _sdk.convert(bytes);
          } catch (_) {}
          if (sdk is List) {
            _same(sdk.sublist(0, got.length), got, r'$');
          }
        }
      }
    });

    test('an element longer than 1 MiB waits for the end', () {
      final long = 'z' * (1 << 21);
      final bytes = utf8.encode(jsonEncode([1, long, 2]));
      final (got, ok) = readIn(bytes, 4096);
      expect(ok, isTrue);
      expect(got, [1, long, 2]);
    });
  });

  group('decodeUtf8JsonInParallel', () {
    Uint8List big(Object? Function(int i) element, {int count = 30000}) =>
        utf8.encode(jsonEncode([for (var i = 0; i < count; i++) element(i)]));

    test('a large array of objects matches the SDK', () async {
      final bytes = big(
        (i) => {
          'id': i,
          'name': 'User $i é',
          'score': i * 1.25,
          'tags': ['t${i % 7}', 'member'],
          'address': {'city': 'City ${i % 100}', 'zip': '${10000 + i}'},
        },
      );
      expect(bytes.length, greaterThan(1 << 20));
      final future = decodeUtf8JsonInParallel(bytes);
      expect(future, isNotNull);
      _same(_sdk.convert(bytes), await future, r'$');
    });

    test('commas inside strings that look like cuts', () async {
      // Every string holds "},{" so many guessed cuts fall inside one;
      // whatever happens the value is the SDK's.
      final bytes = big(
        (i) => {
          'a': '},{"x":[$i],{' * 20,
          'b': [
            {'c': i},
          ],
        },
        count: 6000,
      );
      expect(bytes.length, greaterThan(1 << 20));
      _same(_sdk.convert(bytes), await decodeUtf8JsonInParallel(bytes), r'$');
    });

    test('a broken large array fails with the SDK error', () async {
      final bytes = big((i) => {'id': i, 'name': 'n$i'}, count: 60000);
      final broken = Uint8List.fromList(bytes)..[bytes.length * 3 ~/ 4] = 0x01;
      Object? sdkError;
      try {
        _sdk.convert(broken);
      } catch (e) {
        sdkError = e;
      }
      expect(sdkError, isA<FormatException>());
      await expectLater(
        decodeUtf8JsonInParallel(broken),
        throwsA(isA<FormatException>()),
      );
    });

    test(
      'a broken slice on a helper isolate fails with the SDK error',
      () async {
        final bytes = big((i) => {'id': i, 'name': 'n$i'}, count: 60000);
        // Early in the body: in the first slice, which a helper decodes.
        final broken = Uint8List.fromList(bytes)..[bytes.length ~/ 9] = 0x01;
        Object? sdkError;
        try {
          _sdk.convert(broken);
        } catch (e) {
          sdkError = e;
        }
        expect(sdkError, isA<FormatException>());
        await expectLater(
          decodeUtf8JsonInParallel(broken),
          throwsA(
            isA<FormatException>().having(
              (e) => e.offset,
              'offset',
              (sdkError! as FormatException).offset,
            ),
          ),
        );
      },
    );

    test('small bodies and non-arrays are left to decodeUtf8Json', () {
      expect(decodeUtf8JsonInParallel(utf8.encode('[1,2,3]')), isNull);
      final object = utf8.encode(
        jsonEncode({
          'items': [for (var i = 0; i < 100000; i++) 'item $i'],
        }),
      );
      expect(object.length, greaterThan(1 << 20));
      expect(decodeUtf8JsonInParallel(object), isNull);
    });
  });
}
