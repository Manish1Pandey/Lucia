// Adversarial and property-based tests of the HTTP/2 frame parser and the
// gRPC message deframer. Seeded and repeatable (LUCIA_FUZZ_SEED,
// LUCIA_FUZZ_ITER).
@TestOn('vm') // sockets, zlib or dart:io: not on the web
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/src/framing.dart';
import 'package:lucia_grpc/src/h2/frames.dart';
import 'package:lucia_grpc/src/status.dart';

final int seed =
    int.tryParse(Platform.environment['LUCIA_FUZZ_SEED'] ?? '') ?? 20261220;
final int iterations =
    int.tryParse(Platform.environment['LUCIA_FUZZ_ITER'] ?? '') ?? 20000;

/// Records every event as a comparable string. DATA pieces of one frame
/// are joined, so the log does not depend on how the bytes were chunked.
final class Recorder implements FrameListener {
  final List<String> log = [];
  final List<int> _data = [];
  int dataStarts = 0;

  @override
  void onDataStart(int streamId, int flowLength) {
    dataStarts++;
    log.add('dataStart $streamId $flowLength');
  }

  @override
  void onDataPiece(int streamId, Uint8List piece) => _data.addAll(piece);

  @override
  void onDataEnd(int streamId, bool endStream) {
    log.add('data $streamId $endStream ${_data.join(',')}');
    _data.clear();
  }

  @override
  void onHeaders(
    int streamId,
    Uint8List fragment,
    bool endStream,
    bool endHeaders,
  ) =>
      log.add('headers $streamId $endStream $endHeaders ${fragment.join(',')}');

  @override
  void onContinuation(int streamId, Uint8List fragment, bool endHeaders) =>
      log.add('cont $streamId $endHeaders ${fragment.join(',')}');

  @override
  void onRstStream(int streamId, int errorCode) =>
      log.add('rst $streamId $errorCode');

  @override
  void onSettings(bool ack, List<(int, int)> settings) =>
      log.add('settings $ack $settings');

  @override
  void onPing(bool ack, Uint8List payload) =>
      log.add('ping $ack ${payload.join(',')}');

  @override
  void onGoAway(int lastStreamId, int errorCode, Uint8List debugData) =>
      log.add('goaway $lastStreamId $errorCode ${debugData.join(',')}');

  @override
  void onWindowUpdate(int streamId, int increment) =>
      log.add('wu $streamId $increment');
}

Uint8List frame(
  int type,
  int flags,
  int stream,
  List<int> payload, {
  int? length,
}) {
  final len = length ?? payload.length;
  return Uint8List.fromList([
    (len >> 16) & 0xff,
    (len >> 8) & 0xff,
    len & 0xff,
    type,
    flags,
    (stream >> 24) & 0x7f,
    (stream >> 16) & 0xff,
    (stream >> 8) & 0xff,
    stream & 0xff,
    ...payload,
  ]);
}

List<int> u32(int v) => [
  (v >> 24) & 0xff,
  (v >> 16) & 0xff,
  (v >> 8) & 0xff,
  v & 0xff,
];

/// Feeds [bytes] to a fresh reader, split into random chunks.
/// Returns the log, or the error (only H2Error is allowed).
(List<String>, H2Error?) feed(
  List<int> bytes,
  Random r, {
  int maxFrameSize = 16384,
  bool split = true,
}) {
  final rec = Recorder();
  final reader = FrameReader(rec, maxFrameSize: maxFrameSize);
  final all = Uint8List.fromList(bytes);
  var at = 0;
  try {
    while (at < all.length) {
      final n = split
          ? 1 + r.nextInt(min(all.length - at, 1 + r.nextInt(40)))
          : all.length;
      // A fresh list per chunk, as a socket gives.
      reader.add(Uint8List.fromList(all.sublist(at, at + n)));
      at += n;
    }
  } on H2Error catch (e) {
    return (rec.log, e);
  } catch (e, s) {
    fail('reader threw ${e.runtimeType}, not H2Error: $e\n$s');
  }
  return (rec.log, null);
}

/// One random valid frame sequence element (no open header block at the end).
List<int> randomValidFrames(Random r, int count) {
  final out = <int>[];
  for (var i = 0; i < count; i++) {
    final stream = 1 + 2 * r.nextInt(5);
    switch (r.nextInt(8)) {
      case 0:
        final data = List.generate(r.nextInt(100), (_) => r.nextInt(256));
        if (r.nextBool()) {
          final pad = r.nextInt(20);
          out.addAll(
            frame(
              FrameType.data,
              FrameFlag.padded | (r.nextBool() ? 1 : 0),
              stream,
              [pad, ...data, ...List.filled(pad, 0)],
            ),
          );
        } else {
          out.addAll(frame(FrameType.data, r.nextBool() ? 1 : 0, stream, data));
        }
      case 1:
        final block = List.generate(r.nextInt(60), (_) => r.nextInt(256));
        final cut = block.isEmpty ? 0 : r.nextInt(block.length);
        final pieces = r.nextInt(3);
        if (pieces == 0) {
          out.addAll(
            frame(
              FrameType.headers,
              FrameFlag.endHeaders | (r.nextBool() ? 1 : 0),
              stream,
              block,
            ),
          );
        } else {
          out.addAll(
            frame(FrameType.headers, 0, stream, block.sublist(0, cut)),
          );
          for (var c = 1; c < pieces; c++) {
            out.addAll(frame(FrameType.continuation, 0, stream, const []));
          }
          out.addAll(
            frame(
              FrameType.continuation,
              FrameFlag.endHeaders,
              stream,
              block.sublist(cut),
            ),
          );
        }
      case 2:
        out.addAll(
          frame(FrameType.settings, 0, 0, [
            for (var s = 0; s < r.nextInt(4); s++) ...[
              0,
              1 + r.nextInt(6),
              ...u32(r.nextInt(1 << 20)),
            ],
          ]),
        );
      case 3:
        out.addAll(
          frame(
            FrameType.ping,
            r.nextInt(2),
            0,
            List.generate(8, (_) => r.nextInt(256)),
          ),
        );
      case 4:
        out.addAll(
          frame(
            FrameType.windowUpdate,
            0,
            r.nextBool() ? 0 : stream,
            u32(1 + r.nextInt(1 << 20)),
          ),
        );
      case 5:
        out.addAll(frame(FrameType.rstStream, 0, stream, u32(r.nextInt(14))));
      case 6:
        out.addAll(frame(FrameType.priority, 0, stream, [0, 0, 0, 0, 16]));
      case _:
        // Unknown extension frame type: ignored.
        out.addAll(
          frame(
            0x20 + r.nextInt(200),
            r.nextInt(256),
            stream,
            List.generate(r.nextInt(30), (_) => r.nextInt(256)),
          ),
        );
    }
  }
  return out;
}

void main() {
  group('frame reader: hostile frames', () {
    final r = Random(seed);

    test(
      'frame over SETTINGS_MAX_FRAME_SIZE is FRAME_SIZE_ERROR before any allocation',
      () {
        final (_, e) = feed(
          frame(FrameType.headers, 4, 1, const [], length: 16385).sublist(0, 9),
          r,
        );
        expect(e?.code, H2ErrorCode.frameSizeError);
        expect(e?.streamId, 0);
        final (_, e2) = feed(
          frame(FrameType.data, 0, 1, const [], length: 0xffffff).sublist(0, 9),
          r,
        );
        expect(e2?.code, H2ErrorCode.frameSizeError);
      },
    );

    test('CONTINUATION interleaved with another frame is PROTOCOL_ERROR', () {
      final (_, e) = feed([
        ...frame(FrameType.headers, 0, 1, [0x82]),
        ...frame(FrameType.ping, 0, 0, List.filled(8, 0)),
      ], r);
      expect(e?.code, H2ErrorCode.protocolError);
    });

    test('CONTINUATION on another stream is PROTOCOL_ERROR', () {
      final (_, e) = feed([
        ...frame(FrameType.headers, 0, 1, [0x82]),
        ...frame(FrameType.continuation, 4, 3, [0x82]),
      ], r);
      expect(e?.code, H2ErrorCode.protocolError);
    });

    test('CONTINUATION without HEADERS is PROTOCOL_ERROR', () {
      final (_, e) = feed(frame(FrameType.continuation, 4, 1, [0x82]), r);
      expect(e?.code, H2ErrorCode.protocolError);
    });

    test('an unknown frame type inside a header block is PROTOCOL_ERROR', () {
      final (_, e) = feed([
        ...frame(FrameType.headers, 0, 1, [0x82]),
        ...frame(0xfa, 0, 1, [1, 2, 3]),
      ], r);
      expect(e?.code, H2ErrorCode.protocolError);
    });

    test('PUSH_PROMISE (push disabled) is PROTOCOL_ERROR', () {
      final (_, e) = feed(
        frame(FrameType.pushPromise, 4, 1, [...u32(2), 0x82]),
        r,
      );
      expect(e?.code, H2ErrorCode.protocolError);
      expect(e?.streamId, 0);
    });

    test('padded DATA with pad length >= payload is PROTOCOL_ERROR', () {
      final (_, e) = feed(
        frame(FrameType.data, FrameFlag.padded, 1, [5, 1, 2]),
        r,
      );
      expect(e?.code, H2ErrorCode.protocolError);
      final (_, e2) = feed(frame(FrameType.data, FrameFlag.padded, 1, [1]), r);
      expect(e2?.code, H2ErrorCode.protocolError);
    });

    test('padded HEADERS with too much padding is PROTOCOL_ERROR', () {
      final (_, e) = feed(
        frame(FrameType.headers, FrameFlag.padded | 4, 1, [9, 0x82]),
        r,
      );
      expect(e?.code, H2ErrorCode.protocolError);
    });

    test(
      'HEADERS with PRIORITY flag but too short is an error, not a RangeError',
      () {
        final (_, e) = feed(
          frame(FrameType.headers, FrameFlag.priority | 4, 1, [0, 0]),
          r,
        );
        expect(e, isNotNull);
      },
    );

    test('frames on the wrong stream are errors', () {
      for (final f in [
        frame(FrameType.data, 0, 0, [1]),
        frame(FrameType.headers, 4, 0, [0x82]),
        frame(FrameType.settings, 0, 1, const []),
        frame(FrameType.ping, 0, 1, List.filled(8, 0)),
        frame(FrameType.goAway, 0, 1, List.filled(8, 0)),
        frame(FrameType.rstStream, 0, 0, u32(0)),
        frame(FrameType.priority, 0, 0, [0, 0, 0, 0, 0]),
      ]) {
        final (_, e) = feed(f, r);
        expect(e?.code, H2ErrorCode.protocolError, reason: 'type ${f[3]}');
      }
    });

    test('wrong fixed sizes are FRAME_SIZE_ERROR', () {
      for (final f in [
        frame(FrameType.settings, 0, 0, [0, 1, 0, 0, 0]),
        frame(FrameType.settings, FrameFlag.ack, 0, [0, 1, 0, 0, 0, 0]),
        frame(FrameType.ping, 0, 0, List.filled(7, 0)),
        frame(FrameType.windowUpdate, 0, 0, [0, 0, 1]),
        frame(FrameType.rstStream, 0, 1, [0, 0, 1]),
        frame(FrameType.goAway, 0, 0, [0, 0, 0, 0, 0, 0, 0]),
      ]) {
        final (_, e) = feed(f, r);
        expect(
          e?.code,
          H2ErrorCode.frameSizeError,
          reason: 'type ${f[3]} len ${f.length - 9}',
        );
      }
    });

    test(
      'a never-ending header block is cut off after maxContinuationFrames (ENHANCE_YOUR_CALM)',
      () {
        for (final size in [0, 16000]) {
          final rec = Recorder();
          final reader = FrameReader(rec);
          reader.add(frame(FrameType.headers, 0, 1, List.filled(size, 0x82)));
          H2Error? error;
          var sent = 0;
          try {
            for (; sent < 1000; sent++) {
              reader.add(
                frame(FrameType.continuation, 0, 1, List.filled(size, 0x82)),
              );
            }
          } on H2Error catch (e) {
            error = e;
          }
          expect(error?.code, H2ErrorCode.enhanceYourCalm, reason: 'size $size');
          expect(error?.streamId, 0);
          expect(sent, FrameReader.maxContinuationFrames, reason: 'size $size');
        }
      },
    );

    test('slow drip: one byte at a time parses the same frames', () {
      final bytes = randomValidFrames(Random(seed + 9), 50);
      final rec = Recorder();
      final reader = FrameReader(rec);
      for (final b in bytes) {
        reader.add(Uint8List.fromList([b]));
      }
      final (whole, e) = feed(bytes, r, split: false);
      expect(e, isNull);
      expect(rec.log, whole);
    });
  });

  group('frame reader fuzz (seed $seed)', () {
    test('random bytes never throw anything but H2Error', () {
      final r = Random(seed);
      for (var i = 0; i < iterations; i++) {
        final bytes = List.generate(r.nextInt(80), (_) => r.nextInt(256));
        // Make some frame headers plausible: small lengths.
        if (bytes.length >= 3 && r.nextBool()) {
          bytes[0] = 0;
          bytes[1] = 0;
          bytes[2] = r.nextInt(64);
        }
        if (bytes.length >= 4 && r.nextBool()) bytes[3] = r.nextInt(10);
        feed(bytes, r);
      }
    });

    test('chunking never changes what is parsed', () {
      final r = Random(seed + 1);
      for (var i = 0; i < iterations ~/ 20; i++) {
        final bytes = randomValidFrames(r, 1 + r.nextInt(20));
        final (whole, e1) = feed(bytes, r, split: false);
        final (split, e2) = feed(bytes, r);
        expect(e1, isNull, reason: 'valid stream $i: $e1');
        expect(e2, isNull);
        expect(split, whole, reason: 'stream $i');
      }
    });

    test('mutated valid streams never throw anything but H2Error', () {
      final r = Random(seed + 2);
      for (var i = 0; i < iterations ~/ 4; i++) {
        final bytes = randomValidFrames(r, 1 + r.nextInt(8));
        for (var f = 0; f < 1 + r.nextInt(4); f++) {
          bytes[r.nextInt(bytes.length)] = r.nextInt(256);
        }
        feed(bytes, r);
      }
    });
  });

  group('gRPC deframer', () {
    List<(int, List<int>)> deframe(
      List<int> bytes,
      Random r, {
      int max = 4 << 20,
      bool split = true,
    }) {
      final out = <(int, List<int>)>[];
      final d = GrpcDeframer(
        (p, f) => out.add((f, p.toList())),
        maxMessageBytes: max,
      );
      var at = 0;
      while (at < bytes.length) {
        final n = split
            ? 1 + r.nextInt(min(bytes.length - at, 30))
            : bytes.length;
        d.add(Uint8List.fromList(bytes.sublist(at, at + n)));
        at += n;
      }
      return out;
    }

    test(
      'length prefix over the limit fails resourceExhausted before allocating',
      () {
        final r = Random(seed);
        for (final len in [0xffffffff, 0x7fffffff, (4 << 20) + 1]) {
          expect(
            () => deframe([0, ...u32(len)], r),
            throwsA(
              isA<GrpcError>().having(
                (e) => e.code,
                'code',
                StatusCode.resourceExhausted,
              ),
            ),
          );
        }
      },
    );

    test('chunking never changes the messages (fuzz)', () {
      final r = Random(seed + 3);
      for (var i = 0; i < iterations ~/ 10; i++) {
        final msgs = [
          for (var m = 0; m < r.nextInt(6); m++)
            List.generate(
              r.nextInt(r.nextInt(10) == 0 ? 3000 : 40),
              (_) => r.nextInt(256),
            ),
        ];
        final bytes = [for (final m in msgs) ...grpcFrame(m)];
        expect(
          deframe(bytes, r).map((e) => e.$2).toList(),
          msgs,
          reason: 'case $i',
        );
      }
    });

    test('random bytes only ever throw GrpcError', () {
      final r = Random(seed + 4);
      for (var i = 0; i < iterations; i++) {
        final bytes = List.generate(r.nextInt(40), (_) => r.nextInt(256));
        try {
          deframe(bytes, r, max: 64);
        } on GrpcError {
          // fine
        } catch (e) {
          fail('deframer threw ${e.runtimeType}: $e');
        }
      }
    });
  });
}
