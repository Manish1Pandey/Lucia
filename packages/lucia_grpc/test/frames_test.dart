import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/src/h2/flow.dart';
import 'package:lucia_grpc/src/h2/frames.dart';

final class Recorder implements FrameListener {
  final List<String> events = [];
  final Map<int, BytesBuilder> data = {};

  @override
  void onDataStart(int streamId, int flowLength) =>
      events.add('data-start $streamId $flowLength');

  @override
  void onDataPiece(int streamId, Uint8List piece) =>
      (data[streamId] ??= BytesBuilder()).add(piece);

  @override
  void onDataEnd(int streamId, bool endStream) =>
      events.add('data-end $streamId $endStream');

  @override
  void onHeaders(
    int streamId,
    Uint8List fragment,
    bool endStream,
    bool endHeaders,
  ) => events.add(
    'headers $streamId ${fragment.toList()} $endStream $endHeaders',
  );

  @override
  void onContinuation(int streamId, Uint8List fragment, bool endHeaders) =>
      events.add('continuation $streamId ${fragment.toList()} $endHeaders');

  @override
  void onRstStream(int streamId, int errorCode) =>
      events.add('rst $streamId $errorCode');

  @override
  void onSettings(bool ack, List<(int, int)> settings) =>
      events.add('settings $ack $settings');

  @override
  void onPing(bool ack, Uint8List payload) =>
      events.add('ping $ack ${payload.toList()}');

  @override
  void onGoAway(int lastStreamId, int errorCode, Uint8List debugData) =>
      events.add(
        'goaway $lastStreamId $errorCode ${String.fromCharCodes(debugData)}',
      );

  @override
  void onWindowUpdate(int streamId, int increment) =>
      events.add('window $streamId $increment');
}

Uint8List joined(FrameWriter w) {
  final b = BytesBuilder();
  for (final c in w.take()) {
    b.add(c);
  }
  return b.takeBytes();
}

/// Feeds [bytes] in pieces of [step] bytes.
Recorder parse(
  Uint8List bytes, {
  int step = 1 << 30,
  int maxFrameSize = 16384,
}) {
  final r = Recorder();
  final reader = FrameReader(r, maxFrameSize: maxFrameSize);
  for (var i = 0; i < bytes.length; i += step) {
    reader.add(
      Uint8List.sublistView(
        bytes,
        i,
        i + step > bytes.length ? bytes.length : i + step,
      ),
    );
  }
  return r;
}

void main() {
  group('frames round trip', () {
    late Uint8List bytes;
    final big = Uint8List.fromList(List.generate(20000, (i) => i & 0xff));
    setUp(() {
      final w = FrameWriter()
        ..settings([
          (SettingId.initialWindowSize, 1 << 20),
          (SettingId.enablePush, 0),
        ])
        ..settingsAck()
        ..ping(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]))
        ..windowUpdate(0, 1000)
        ..windowUpdate(3, 7)
        ..rstStream(5, H2ErrorCode.cancel)
        ..goAway(7, H2ErrorCode.noError, 'bye'.codeUnits)
        ..headers(
          1,
          Uint8List.fromList(List.generate(40, (i) => i)),
          endStream: false,
          maxFrameSize: 16,
        )
        ..frameHeader(5, FrameType.data, FrameFlag.endStream, 1)
        ..bytes(Uint8List.fromList([9, 8, 7, 6, 5]))
        ..frameHeader(big.length, FrameType.data, 0, 3)
        ..bytes(big);
      bytes = joined(w);
    });

    for (final step in [1, 2, 7, 9, 100, 1 << 30]) {
      test('fed in pieces of $step', () {
        final r = parse(bytes, step: step, maxFrameSize: 32768);
        expect(r.events, [
          'settings false [(4, 1048576), (2, 0)]',
          'settings true []',
          'ping false [1, 2, 3, 4, 5, 6, 7, 8]',
          'window 0 1000',
          'window 3 7',
          'rst 5 8',
          'goaway 7 0 bye',
          'headers 1 ${List.generate(16, (i) => i)} false false',
          'continuation 1 ${List.generate(16, (i) => i + 16)} false',
          'continuation 1 ${List.generate(8, (i) => i + 32)} true',
          'data-start 1 5',
          'data-end 1 true',
          'data-start 3 20000',
          'data-end 3 false',
        ]);
        expect(r.data[1]!.toBytes(), [9, 8, 7, 6, 5]);
        expect(r.data[3]!.toBytes(), big);
      });
    }
  });

  test('large payloads are queued without a copy', () {
    final payload = Uint8List(10000);
    final w = FrameWriter()
      ..frameHeader(payload.length, FrameType.data, 0, 1)
      ..bytes(payload);
    final chunks = w.take();
    expect(chunks, hasLength(2));
    expect(identical(chunks[1], payload), isTrue);
  });

  test('padded DATA and HEADERS', () {
    final w = FrameWriter()
      // DATA, padded: pad length 3, data [1, 2], padding 3 bytes.
      ..frameHeader(
        6,
        FrameType.data,
        FrameFlag.padded | FrameFlag.endStream,
        1,
      )
      ..bytes(Uint8List.fromList([3, 1, 2, 0, 0, 0]))
      // HEADERS, padded with priority: pad 2, 5 priority bytes, block [7], 2 pad.
      ..frameHeader(
        9,
        FrameType.headers,
        FrameFlag.padded | FrameFlag.priority | FrameFlag.endHeaders,
        3,
      )
      ..bytes(Uint8List.fromList([2, 0, 0, 0, 0, 0, 7, 0, 0]));
    final bytes = joined(w);
    for (final step in [1, 3, 100]) {
      final r = parse(bytes, step: step);
      expect(r.events, [
        'data-start 1 6',
        'data-end 1 true',
        'headers 3 [7] false true',
      ]);
      expect(r.data[1]!.toBytes(), [1, 2]);
    }
  });

  group('framing errors', () {
    H2Error errorOf(void Function(FrameWriter w) build, {int max = 16384}) {
      final w = FrameWriter();
      build(w);
      try {
        parse(joined(w), maxFrameSize: max);
      } on H2Error catch (e) {
        return e;
      }
      fail('no error');
    }

    test('frame over MAX_FRAME_SIZE', () {
      final e = errorOf((w) => w.frameHeader(16385, FrameType.data, 0, 1));
      expect(e.code, H2ErrorCode.frameSizeError);
    });
    test('DATA on stream 0', () {
      expect(
        errorOf(
          (w) => w
            ..frameHeader(1, FrameType.data, 0, 0)
            ..byte(0),
        ).code,
        H2ErrorCode.protocolError,
      );
    });
    test('padding longer than the frame', () {
      expect(
        errorOf(
          (w) => w
            ..frameHeader(2, FrameType.data, FrameFlag.padded, 1)
            ..byte(5)
            ..byte(0),
        ).code,
        H2ErrorCode.protocolError,
      );
    });
    test('another frame inside a header block', () {
      final e = errorOf(
        (w) => w
          ..frameHeader(1, FrameType.headers, 0, 1)
          ..byte(0x82)
          ..frameHeader(4, FrameType.windowUpdate, 0, 0)
          ..u32(1),
      );
      expect(e.code, H2ErrorCode.protocolError);
    });
    test('CONTINUATION on another stream', () {
      final e = errorOf(
        (w) => w
          ..frameHeader(1, FrameType.headers, 0, 1)
          ..byte(0x82)
          ..frameHeader(1, FrameType.continuation, FrameFlag.endHeaders, 3)
          ..byte(0x82),
      );
      expect(e.code, H2ErrorCode.protocolError);
    });
    test('CONTINUATION without HEADERS', () {
      expect(
        errorOf(
          (w) => w
            ..frameHeader(1, FrameType.continuation, FrameFlag.endHeaders, 1)
            ..byte(0x82),
        ).code,
        H2ErrorCode.protocolError,
      );
    });
    test('PUSH_PROMISE', () {
      expect(
        errorOf(
          (w) => w
            ..frameHeader(4, FrameType.pushPromise, FrameFlag.endHeaders, 1)
            ..u32(2),
        ).code,
        H2ErrorCode.protocolError,
      );
    });
    test('SETTINGS of a wrong length, on a stream, ACK with payload', () {
      expect(
        errorOf(
          (w) => w
            ..frameHeader(5, FrameType.settings, 0, 0)
            ..u32(0)
            ..byte(0),
        ).code,
        H2ErrorCode.frameSizeError,
      );
      expect(
        errorOf((w) => w..frameHeader(0, FrameType.settings, 0, 1)).code,
        H2ErrorCode.protocolError,
      );
      expect(
        errorOf(
          (w) => w
            ..frameHeader(6, FrameType.settings, FrameFlag.ack, 0)
            ..u32(0)
            ..byte(0)
            ..byte(0),
        ).code,
        H2ErrorCode.frameSizeError,
      );
    });
    test('PING of a wrong length or on a stream', () {
      expect(
        errorOf(
          (w) => w
            ..frameHeader(4, FrameType.ping, 0, 0)
            ..u32(0),
        ).code,
        H2ErrorCode.frameSizeError,
      );
      expect(
        errorOf(
          (w) => w
            ..frameHeader(8, FrameType.ping, 0, 1)
            ..u32(0)
            ..u32(0),
        ).code,
        H2ErrorCode.protocolError,
      );
    });
    test('WINDOW_UPDATE and RST_STREAM of a wrong length', () {
      expect(
        errorOf(
          (w) => w
            ..frameHeader(3, FrameType.windowUpdate, 0, 0)
            ..byte(0)
            ..byte(0)
            ..byte(1),
        ).code,
        H2ErrorCode.frameSizeError,
      );
      expect(
        errorOf(
          (w) => w
            ..frameHeader(3, FrameType.rstStream, 0, 1)
            ..byte(0)
            ..byte(0)
            ..byte(1),
        ).code,
        H2ErrorCode.frameSizeError,
      );
      expect(
        errorOf(
          (w) => w
            ..frameHeader(4, FrameType.rstStream, 0, 0)
            ..u32(1),
        ).code,
        H2ErrorCode.protocolError,
      );
    });
    test('GOAWAY too short', () {
      expect(
        errorOf(
          (w) => w
            ..frameHeader(4, FrameType.goAway, 0, 0)
            ..u32(1),
        ).code,
        H2ErrorCode.frameSizeError,
      );
    });
    test('PRIORITY of a wrong length is a stream error', () {
      final e = errorOf(
        (w) => w
          ..frameHeader(4, FrameType.priority, 0, 3)
          ..u32(1),
      );
      expect(e.code, H2ErrorCode.frameSizeError);
      expect(e.streamId, 3);
    });
  });

  test('a stream-level error is reported and parsing goes on', () {
    final r = Recorder();
    final errors = <H2Error>[];
    final reader = FrameReader(r)..onStreamError = errors.add;
    final w = FrameWriter()
      ..frameHeader(4, FrameType.priority, 0, 3)
      ..u32(1)
      ..ping(Uint8List(8));
    reader.add(joined(w));
    expect(errors.single.streamId, 3);
    expect(r.events, ['ping false [0, 0, 0, 0, 0, 0, 0, 0]']);
  });

  test('a CONTINUATION flood is cut off', () {
    final w = FrameWriter()
      ..frameHeader(1, FrameType.headers, 0, 1)
      ..byte(0x82);
    for (var i = 0; i < FrameReader.maxContinuationFrames + 1; i++) {
      w.frameHeader(0, FrameType.continuation, 0, 1);
    }
    expect(
      () => parse(joined(w)),
      throwsA(isA<H2Error>().having((e) => e.code, 'code', H2ErrorCode.enhanceYourCalm)),
    );
  });

  test('unknown frame types are ignored', () {
    final w = FrameWriter()
      ..frameHeader(3, 0x42, 0, 0)
      ..byte(1)
      ..byte(2)
      ..byte(3)
      ..ping(Uint8List(8), ack: true);
    expect(parse(joined(w)).events, ['ping true [0, 0, 0, 0, 0, 0, 0, 0]']);
  });

  test('END_STREAM is set on a frame still in the buffer', () {
    final w = FrameWriter()..frameHeader(1, FrameType.data, 0, 1);
    final gen = w.generation;
    final pos = w.lastHeaderPos;
    w
      ..byte(7)
      ..setFlag(pos, FrameFlag.endStream);
    expect(w.generation, gen);
    expect(parse(joined(w)).events, ['data-start 1 1', 'data-end 1 true']);
  });

  group('flushTo', () {
    // Collects what a socket would get; [limit] bytes per call at most
    // (null: all), and the lists it was handed.
    (Uint8List, List<Uint8List>, List<(Uint8List, int, int)>?) flush(
      FrameWriter w, {
      int? takeAt,
      int? limit,
    }) {
      final out = BytesBuilder();
      final lists = <Uint8List>[];
      var call = 0;
      final rest = w.flushTo((list, start, end) {
        lists.add(list);
        var n = end - start;
        if (takeAt != null && call == takeAt && limit != null && limit < n) {
          n = limit;
        }
        call++;
        out.add(Uint8List.sublistView(list, start, start + n));
        return n;
      });
      return (out.takeBytes(), lists, rest);
    }

    FrameWriter sample(Uint8List big) {
      return FrameWriter()
        ..windowUpdate(0, 1000)
        ..frameHeader(big.length, FrameType.data, 0, 1)
        ..bytes(big)
        ..frameHeader(big.length, FrameType.data, FrameFlag.endStream, 3)
        ..bytes(big)
        ..ping(Uint8List(8), ack: true);
    }

    test('large payloads go out as the caller\'s list, in order', () {
      final big = Uint8List.fromList(List.generate(10000, (i) => i & 0xff));
      final expected = joined(sample(big));
      final w = sample(big);
      final (bytes, lists, rest) = flush(w);
      expect(rest, isNull);
      expect(bytes, expected);
      expect(lists.where((l) => identical(l, big)), hasLength(2));
      expect(w.isEmpty, isTrue);
      expect(parse(bytes).events, [
        'window 0 1000',
        'data-start 1 10000',
        'data-end 1 false',
        'data-start 3 10000',
        'data-end 3 true',
        'ping true [0, 0, 0, 0, 0, 0, 0, 0]',
      ]);
    });

    test('a short write returns the rest, still valid after reuse', () {
      final big = Uint8List.fromList(List.generate(10000, (i) => i & 0xff));
      final expected = joined(sample(big));
      final w = sample(big);
      // The first call (a frame header from the writer's buffer) takes 3.
      final (first, _, rest) = flush(w, takeAt: 0, limit: 3);
      expect(rest, isNotNull);
      expect(w.isEmpty, isTrue);
      // The writer is reused at once: the rest must not change.
      w
        ..ping(Uint8List.fromList([9, 9, 9, 9, 9, 9, 9, 9]))
        ..windowUpdate(5, 5);
      final b = BytesBuilder()..add(first);
      for (final (list, start, end) in rest!) {
        b.add(Uint8List.sublistView(list, start, end));
      }
      expect(b.takeBytes(), expected);
      expect(parse(joined(w)).events, [
        'ping false [9, 9, 9, 9, 9, 9, 9, 9]',
        'window 5 5',
      ]);
    });

    test('END_STREAM can be set on a large DATA frame until the flush', () {
      final big = Uint8List(10000);
      final w = FrameWriter()..frameHeader(big.length, FrameType.data, 0, 1);
      final gen = w.generation;
      final pos = w.lastHeaderPos;
      w.bytes(big);
      expect(w.generation, gen);
      w.setFlag(pos, FrameFlag.endStream);
      final (bytes, _, _) = flush(w);
      expect(w.generation, isNot(gen));
      expect(parse(bytes).events, ['data-start 1 10000', 'data-end 1 true']);
    });

    test('a growing buffer keeps queued header bytes intact', () {
      final big = Uint8List(10000);
      final w = FrameWriter(capacity: 16);
      for (var i = 1; i <= 7; i += 2) {
        w
          ..frameHeader(big.length, FrameType.data, 0, i)
          ..bytes(big)
          ..windowUpdate(i, i)
          ..windowUpdate(0, i);
      }
      final (bytes, _, rest) = flush(w);
      expect(rest, isNull);
      expect(parse(bytes).events, [
        for (var i = 1; i <= 7; i += 2) ...[
          'data-start $i 10000',
          'data-end $i false',
          'window $i $i',
          'window 0 $i',
        ],
      ]);
    });
  });

  group('flow control maths', () {
    test('send window: grow, use, overflow', () {
      final window = SendWindow(65535);
      expect(window.grow(1000), isTrue);
      expect(window.size, 66535);
      window.use(66535);
      expect(window.size, 0);
      expect(window.grow(maxWindow), isTrue);
      expect(window.grow(1), isFalse, reason: 'past 2^31-1');
      expect(window.size, maxWindow);
    });

    test('send window: a SETTINGS decrease can make it negative', () {
      final window = SendWindow(65535)..use(60000);
      expect(window.adjust(16384 - 65535), isTrue);
      expect(window.size, 5535 + 16384 - 65535);
      expect(window.size, isNegative);
      expect(window.grow(50000), isTrue);
      expect(window.size, 5535 + 16384 - 65535 + 50000);
    });

    test('receive window: credit given back at half the window', () {
      final window = ReceiveWindow(1000);
      expect(window.receive(400), isTrue);
      expect(window.consume(400), 0);
      expect(window.available, 600);
      expect(window.receive(200), isTrue);
      expect(window.consume(200), 600);
      expect(window.available, 1000);
      expect(window.unacked, 0);
    });

    test('receive window: the peer passing it is an error', () {
      final window = ReceiveWindow(100);
      expect(window.receive(100), isTrue);
      expect(window.receive(1), isFalse);
    });

    test('receive window: flush gives back what was consumed', () {
      final window = ReceiveWindow(1000)..receive(10);
      expect(window.consume(10), 0);
      expect(window.flush(), 10);
      expect(window.flush(), 0);
    });
  });

  group('stream state machine', () {
    test('request then response', () {
      final s = StreamMachine();
      expect(s.state, StreamState.idle);
      s.sendHeaders(endStream: false);
      expect(s.state, StreamState.open);
      expect(s.canSend, isTrue);
      expect(s.receive(endStream: false), isNull);
      s.sendEnd();
      expect(s.state, StreamState.halfClosedLocal);
      expect(s.canSend, isFalse);
      expect(s.receive(endStream: false), isNull);
      expect(s.receive(endStream: true), isNull);
      expect(s.state, StreamState.closed);
      expect(s.receive(endStream: false), H2ErrorCode.streamClosed);
    });

    test('response ends first', () {
      final s = StreamMachine()..sendHeaders(endStream: false);
      expect(s.receive(endStream: true), isNull);
      expect(s.state, StreamState.halfClosedRemote);
      expect(s.canSend, isTrue);
      expect(s.receive(endStream: false), H2ErrorCode.streamClosed);
      s.sendEnd();
      expect(s.state, StreamState.closed);
    });

    test('HEADERS with END_STREAM goes to half-closed (local)', () {
      final s = StreamMachine()..sendHeaders(endStream: true);
      expect(s.state, StreamState.halfClosedLocal);
      expect(s.sendEnd, throwsStateError);
    });

    test('frames on an idle stream', () {
      expect(
        StreamMachine().receive(endStream: false),
        H2ErrorCode.protocolError,
      );
    });

    test('reset closes', () {
      final s = StreamMachine()
        ..sendHeaders(endStream: false)
        ..reset();
      expect(s.state, StreamState.closed);
      expect(() => s.sendHeaders(endStream: false), throwsStateError);
    });
  });
}
