import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/lucia_grpc.dart';
import 'package:lucia_grpc/src/framing.dart';
import 'package:lucia_grpc/src/method.dart' show decodeTimeout, encodeTimeout;
import 'package:lucia_grpc/src/status.dart';

void main() {
  group('message framing', () {
    final messages = [
      Uint8List.fromList([1, 2, 3]),
      Uint8List(0),
      Uint8List.fromList(List.generate(1000, (i) => i & 0xff)),
      Uint8List.fromList([42]),
    ];
    final wire = Uint8List.fromList([
      for (final m in messages) ...grpcFrame(m, compressed: m.length == 1),
    ]);

    for (final step in [1, 2, 3, 5, 6, 7, 100, 1 << 20]) {
      test('split every $step bytes', () {
        final seen = <(List<int>, int)>[];
        final d = GrpcDeframer((p, f) => seen.add((p.toList(), f)));
        for (var i = 0; i < wire.length; i += step) {
          d.add(
            Uint8List.sublistView(
              wire,
              i,
              i + step > wire.length ? wire.length : i + step,
            ),
          );
        }
        expect(d.isEmpty, isTrue);
        expect(
          seen.map((s) => s.$1).toList(),
          messages.map((m) => m.toList()).toList(),
        );
        expect(seen.map((s) => s.$2).toList(), [0, 0, 0, 1]);
      });
    }

    test('a message inside one chunk is a view, not a copy', () {
      Uint8List? got;
      final copy = Uint8List.fromList(wire);
      GrpcDeframer((p, _) => got ??= p).add(copy);
      copy[5] = 99;
      expect(got![0], 99);
    });

    test('a cut message is reported by isEmpty', () {
      final d = GrpcDeframer((_, _) {})..add(Uint8List.sublistView(wire, 0, 4));
      expect(d.isEmpty, isFalse);
    });

    test('the size limit is checked from the prefix', () {
      final d = GrpcDeframer((_, _) {}, maxMessageBytes: 999);
      expect(
        () => d.add(grpcFrame(Uint8List(1000)).sublist(0, 5)),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.resourceExhausted,
          ),
        ),
      );
    });
  });

  group('grpc-timeout', () {
    test('encodes with at most 8 digits, rounding up', () {
      expect(encodeTimeout(const Duration(milliseconds: 100)), '100000u');
      expect(encodeTimeout(const Duration(seconds: 99)), '99000000u');
      expect(encodeTimeout(const Duration(seconds: 100)), '100000m');
      expect(encodeTimeout(const Duration(days: 2)), '172800S');
      expect(encodeTimeout(const Duration(days: 2000)), '2880000M');
      expect(encodeTimeout(Duration.zero), '1n');
      for (final d in [
        const Duration(microseconds: 1),
        const Duration(milliseconds: 1234),
        const Duration(hours: 5),
        const Duration(days: 4000),
      ]) {
        final e = encodeTimeout(d);
        expect(e.length, lessThanOrEqualTo(9));
        expect(decodeTimeout(e)! >= d, isTrue, reason: e);
      }
    });
    test('decodes every unit', () {
      expect(decodeTimeout('5H'), const Duration(hours: 5));
      expect(decodeTimeout('5M'), const Duration(minutes: 5));
      expect(decodeTimeout('5S'), const Duration(seconds: 5));
      expect(decodeTimeout('5m'), const Duration(milliseconds: 5));
      expect(decodeTimeout('5u'), const Duration(microseconds: 5));
      expect(decodeTimeout('5000n'), const Duration(microseconds: 5));
      expect(decodeTimeout('123456789m'), isNull);
      expect(decodeTimeout('5x'), isNull);
    });
  });

  group('status', () {
    test('grpc-message percent coding round-trips', () {
      const text = 'bad: 100% wrong, café ✓\nnext';
      final encoded = encodeGrpcMessage(text);
      expect(encoded, isNot(contains('é')));
      expect(encoded, contains('%25'));
      expect(decodeGrpcMessage(encoded), text);
      expect(decodeGrpcMessage('plain'), 'plain');
      expect(decodeGrpcMessage('%zz ok'), '%zz ok');
      // int.tryParse would take signs and whitespace as hex digits.
      expect(decodeGrpcMessage('100% done'), '100% done');
      expect(decodeGrpcMessage('%+4'), '%+4');
      expect(decodeGrpcMessage('50%-1 off'), '50%-1 off');
      expect(decodeGrpcMessage('% 9x'), '% 9x');
      expect(decodeGrpcMessage('%4a%4A'), 'JJ');
    });

    test('google.rpc.Status details are split into type URL and bytes', () {
      // Status{code: 3, message: "bad", details: [Any{type_url, value}]}
      final typeUrl = utf8.encode('type.googleapis.com/google.rpc.ErrorInfo');
      final value = [10, 3, 0x61, 0x62, 0x63];
      final any = [10, typeUrl.length, ...typeUrl, 18, value.length, ...value];
      final status = Uint8List.fromList([
        8,
        3,
        18,
        3,
        ...utf8.encode('bad'),
        26,
        any.length,
        ...any,
      ]);
      final error = GrpcError.full(
        StatusCode.invalidArgument,
        'bad',
        details: status,
      );
      final details = error.statusDetails;
      expect(details, hasLength(1));
      expect(
        details.single.typeUrl,
        'type.googleapis.com/google.rpc.ErrorInfo',
      );
      expect(details.single.typeName, 'google.rpc.ErrorInfo');
      expect(details.single.value, value);
    });

    test('broken details give an empty list', () {
      final error = GrpcError.full(
        StatusCode.internal,
        'x',
        details: Uint8List.fromList([26, 50, 1]),
      );
      expect(error.statusDetails, isEmpty);
    });

    test('-bin values decode with or without padding', () {
      expect(decodeBinaryHeader('AQID'), [1, 2, 3]);
      expect(decodeBinaryHeader('AQI'), [1, 2]);
      expect(decodeBinaryHeader('AQ=='), [1]);
    });

    test('bugs and expected failures', () {
      for (final code in [
        StatusCode.unknown,
        StatusCode.internal,
        StatusCode.unimplemented,
        StatusCode.dataLoss,
      ]) {
        expect(GrpcError(code).isBug, isTrue, reason: StatusCode.name(code));
      }
      for (final code in [
        StatusCode.cancelled,
        StatusCode.unavailable,
        StatusCode.deadlineExceeded,
        StatusCode.notFound,
        StatusCode.invalidArgument,
        StatusCode.unauthenticated,
      ]) {
        expect(GrpcError(code).isBug, isFalse, reason: StatusCode.name(code));
      }
    });

    test('HTTP status mapping', () {
      expect(StatusCode.fromHttpStatus(400), StatusCode.internal);
      expect(StatusCode.fromHttpStatus(401), StatusCode.unauthenticated);
      expect(StatusCode.fromHttpStatus(403), StatusCode.permissionDenied);
      expect(StatusCode.fromHttpStatus(404), StatusCode.unimplemented);
      for (final s in [429, 502, 503, 504]) {
        expect(StatusCode.fromHttpStatus(s), StatusCode.unavailable);
      }
      expect(StatusCode.fromHttpStatus(500), StatusCode.unknown);
    });

    test('names and toString', () {
      expect(StatusCode.name(14), 'UNAVAILABLE');
      expect(StatusCode.name(99), 'CODE_99');
      expect(
        '${GrpcError(StatusCode.notFound, 'no user')}',
        'GrpcError(NOT_FOUND: no user)',
      );
      expect(GrpcError.unprocessed('refused').unprocessed, isTrue);
    });
  });

  group('call options', () {
    test('merge: the other side wins, metadata joined', () {
      const a = CallOptions(
        metadata: {'a': '1', 'b': '1'},
        timeout: Duration(seconds: 1),
        compression: 'gzip',
      );
      const b = CallOptions(metadata: {'b': '2'}, waitForReady: true);
      final m = a.merge(b);
      expect(m.metadata, {'a': '1', 'b': '2'});
      expect(m.timeout, const Duration(seconds: 1));
      expect(m.compression, 'gzip');
      expect(m.waitForReady, isTrue);
      expect(a.merge(null), same(a));
    });

    test('Method.proto encodes with writeToBuffer', () {
      final m = Method<_FakeProto, List<int>>.proto('/x.Y/Z', (b) => b);
      expect(m.encode(_FakeProto()), [1, 2, 3]);
      expect(m.path, '/x.Y/Z');
    });
  });
}

class _FakeProto {
  Uint8List writeToBuffer() => Uint8List.fromList([1, 2, 3]);
}
