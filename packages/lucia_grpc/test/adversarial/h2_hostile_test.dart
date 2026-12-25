// The lucia_grpc client against a hostile HTTP/2 server.
//
// Every case expects what RFC 9113 / RFC 7541 / the gRPC HTTP/2 protocol
// say: a clean GrpcError (or a connection error the call sees as one),
// never a hang (each call has a deadline and every test a timeout; a call
// that only ends at its deadline counts as a hang unless the case is about
// silence), and no uncaught async error (flutter_test fails the test).
@TestOn('vm') // sockets, zlib or dart:io: not on the web
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/io.dart';

import '../support/tls_cert.dart';
import 'support/hostile_server.dart';

final raw = Method<List<int>, List<int>>('/adv.Svc/Call', (r) => r, (b) => b);

const fastConnection = ConnectionOptions(
  connectTimeout: Duration(seconds: 2),
  backoffBase: Duration(milliseconds: 20),
  backoffMax: Duration(milliseconds: 100),
);

/// RFC 9113 error codes.
const protocolError = 0x1,
    flowControlError = 0x3,
    streamClosed = 0x5,
    frameSizeError = 0x6,
    compressionError = 0x9,
    enhanceYourCalm = 0xb;

const t20 = Timeout(Duration(seconds: 20));

late HostileServer server;
late Http2Channel channel;

Future<void> serve(
  Scenario scenario, {
  ConnectionOptions connection = fastConnection,
  Duration deadline = const Duration(seconds: 4),
}) async {
  server = await HostileServer.start(scenario);
  channel = Http2Channel(
    '127.0.0.1',
    port: server.port,
    security: const ChannelSecurity.insecure(),
    connection: connection,
    options: CallOptions(timeout: deadline),
  );
}

/// The call must fail with a GrpcError (in [codes] when given), well before
/// its deadline.
Future<GrpcError> failsCleanly(
  Future<Object?> call, {
  Set<int>? codes,
  Duration within = const Duration(seconds: 3),
}) async {
  final sw = Stopwatch()..start();
  try {
    final r = await call;
    fail('the call succeeded with ${r is List ? '${r.length} items' : r}');
  } on GrpcError catch (e) {
    expect(
      e.code,
      isNot(StatusCode.deadlineExceeded),
      reason: 'the call hung until its deadline: $e',
    );
    if (codes != null) {
      expect(codes, contains(e.code), reason: 'got $e');
    }
    expect(sw.elapsed, lessThan(within), reason: 'too slow: $e');
    return e;
  } on Object catch (e) {
    fail('the call failed with ${e.runtimeType}, not GrpcError: $e');
  }
}

Future<List<int>> unary([List<int> body = const [1, 2, 3]]) =>
    channel.unary<List<int>, List<int>>(raw, body);

/// Waits for the client's GOAWAY on the first connection; returns its code.
Future<int?> clientGoAway() async {
  final peer = server.peers.first;
  try {
    await peer.waitFor(
      (f) => f.type == Ft.goaway,
      timeout: const Duration(seconds: 2),
    );
  } on TimeoutException {
    return null;
  } on StateError {
    // The socket closed with no GOAWAY seen.
    return null;
  }
  return peer.goawayCode;
}

/// Sends [blockBytes] as HEADERS plus CONTINUATION frames of [piece] bytes.
void sendBlock(
  H2Peer p,
  int stream,
  List<int> blockBytes, {
  bool endStream = false,
  int piece = 16000,
}) {
  var at = 0;
  var first = true;
  do {
    final end = (at + piece) < blockBytes.length
        ? at + piece
        : blockBytes.length;
    final last = end == blockBytes.length;
    p.send(
      frame(
        first ? Ft.headers : Ft.continuation,
        (last ? Ff.endHeaders : 0) | (first && endStream ? Ff.endStream : 0),
        stream,
        blockBytes.sublist(at, end),
      ),
    );
    first = false;
    at = end;
  } while (at < blockBytes.length);
}

void main() {
  tearDown(() async {
    await channel.terminate();
    await server.close();
    // Checks made inside a server scenario must not be lost.
    expect(server.scenarioErrors.whereType<TestFailure>(), isEmpty);
  });

  test('control: a well-behaved answer works', () async {
    await serve((p) async {
      p.handshake();
      final req = await p.waitRequest();
      await p.requestEnd(req.stream);
      p.respondOk(req.stream, [
        [9, 8, 7],
      ]);
    });
    expect(await unary(), [9, 8, 7]);
  }, timeout: t20);

  group('HPACK bombs', () {
    test('huge dynamic table size update: COMPRESSION_ERROR', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        p.send(
          frame(Ft.headers, Ff.endHeaders, req.stream, [
            ...hpackInt(1 << 28, 5, 0x20),
            ...okResponseHeaders(),
          ]),
        );
      });
      await failsCleanly(unary());
      expect(await clientGoAway(), compressionError);
    }, timeout: t20);

    test('index past the tables: COMPRESSION_ERROR', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        p.send(frame(Ft.headers, Ff.endHeaders, req.stream, [0xff, 0x40]));
      });
      await failsCleanly(unary());
      expect(await clientGoAway(), compressionError);
    }, timeout: t20);

    test('Huffman with EOS in the data: COMPRESSION_ERROR', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        p.send(
          frame(Ft.headers, Ff.endHeaders, req.stream, [
            0x00,
            0x01,
            0x78,
            0x84,
            0xff,
            0xff,
            0xff,
            0xff,
          ]),
        );
      });
      await failsCleanly(unary());
      expect(await clientGoAway(), compressionError);
    }, timeout: t20);

    test('Huffman with bad padding: COMPRESSION_ERROR', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        p.send(
          frame(Ft.headers, Ff.endHeaders, req.stream, [
            0x00,
            0x01,
            0x78,
            0x82,
            0x1f,
            0xff,
          ]),
        );
      });
      await failsCleanly(unary());
      expect(await clientGoAway(), compressionError);
    }, timeout: t20);

    test(
      'oversized header list (one 100 KB value): resourceExhausted',
      () async {
        await serve((p) async {
          p.handshake();
          final req = await p.waitRequest();
          sendBlock(p, req.stream, [
            ...okResponseHeaders(),
            ...literal('x-big', 'v' * 100000),
          ]);
        });
        await failsCleanly(unary(), codes: {StatusCode.resourceExhausted});
      },
      timeout: t20,
    );

    test(
      'table-reference bomb (7 KB frame -> 12 MB of headers) fails fast',
      () async {
        // One 4000-byte entry, then 3000 one-byte references to it.
        await serve((p) async {
          p.handshake();
          final req = await p.waitRequest();
          sendBlock(p, req.stream, [
            ...okResponseHeaders(),
            0x40,
            ...hpackString('x-b'.codeUnits),
            ...hpackString(List.filled(4000, 0x76)),
            ...List.filled(3000, 0xbe),
          ]);
        });
        await failsCleanly(
          unary(),
          codes: {StatusCode.resourceExhausted},
          within: const Duration(seconds: 1),
        );
      },
      timeout: t20,
    );
  });

  group('frames', () {
    test('DATA over SETTINGS_MAX_FRAME_SIZE: FRAME_SIZE_ERROR', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        p.send(
          frame(Ft.headers, Ff.endHeaders, req.stream, okResponseHeaders()),
        );
        p.send(frame(Ft.data, 0, req.stream, List.filled(16385, 0)));
      });
      await failsCleanly(unary());
      expect(await clientGoAway(), frameSizeError);
    }, timeout: t20);

    test(
      'CONTINUATION flood (growing block): bounded, ENHANCE_YOUR_CALM',
      () async {
        await serve((p) async {
          p.handshake();
          final req = await p.waitRequest();
          p.send(frame(Ft.headers, 0, req.stream, okResponseHeaders()));
          for (var i = 0; i < 2000 && !p.isClosed; i++) {
            p.send(
              frame(Ft.continuation, 0, req.stream, List.filled(16000, 0x82)),
            );
            if (i % 50 == 0) await p.flush();
          }
        });
        await failsCleanly(unary());
        expect(await clientGoAway(), enhanceYourCalm);
      },
      timeout: t20,
    );

    test(
      'CONTINUATION flood of empty frames (CVE-2024-27316 style) is cut off',
      () async {
        await serve((p) async {
          p.handshake();
          final req = await p.waitRequest();
          p.send(frame(Ft.headers, 0, req.stream, okResponseHeaders()));
          final empty = frame(Ft.continuation, 0, req.stream, const []);
          final burst = [for (var i = 0; i < 10000; i++) ...empty];
          for (var i = 0; i < 100 && !p.isClosed; i++) {
            p.send(burst);
            await p.flush();
          }
        });
        await failsCleanly(unary());
        expect(await clientGoAway(), enhanceYourCalm);
      },
      timeout: t20,
    );

    test('never-ending header block: the deadline ends the call', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        p.send(frame(Ft.headers, 0, req.stream, okResponseHeaders()));
      }, deadline: const Duration(milliseconds: 500));
      final sw = Stopwatch()..start();
      await expectLater(
        unary(),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.deadlineExceeded,
          ),
        ),
      );
      expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
    }, timeout: t20);

    test(
      'stream-level frame error does not lose the frames after it in the same read',
      () async {
        // PRIORITY of 4 bytes on idle stream 99 is a stream error
        // (FRAME_SIZE_ERROR, RFC 9113 6.3); the valid answer on stream 1 that
        // follows in the same TCP segment must still be parsed.
        await serve((p) async {
          p.handshake();
          final req = await p.waitRequest();
          await p.requestEnd(req.stream);
          p.send([
            ...frame(Ft.priority, 0, req.stream + 98, [0, 0, 0, 0]),
            ...frame(
              Ft.headers,
              Ff.endHeaders,
              req.stream,
              okResponseHeaders(),
            ),
            ...frame(Ft.data, 0, req.stream, grpcMessage([5])),
            ...frame(
              Ft.headers,
              Ff.endHeaders | Ff.endStream,
              req.stream,
              trailers(),
            ),
          ]);
        });
        expect(await unary(), [5]);
      },
      timeout: t20,
    );

    test('unknown extension frames are ignored', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        await p.requestEnd(req.stream);
        p.send(frame(0xbb, 0xff, req.stream, [1, 2, 3]));
        p.send(frame(0xbc, 0, 0, List.filled(100, 7)));
        p.respondOk(req.stream, [
          [1],
        ]);
      });
      expect(await unary(), [1]);
    }, timeout: t20);
  });

  group('flow-control abuse', () {
    test(
      'connectionWindowSize below 65535: a 16384-byte DATA frame is legal',
      () async {
        // The peer's connection window starts at 65535 whatever the
        // client wants; one full DATA frame must not be a flow error.
        await serve((p) async {
          p.handshake();
          final req = await p.waitRequest();
          await p.requestEnd(req.stream);
          p.respondOk(req.stream, [List.filled(16379, 7)]);
        }, connection: const ConnectionOptions(connectionWindowSize: 8192));
        expect((await unary()).length, 16379);
        expect(await clientGoAway(), isNull);
      },
      timeout: t20,
    );

    test('WINDOW_UPDATE of 0 on the connection: PROTOCOL_ERROR', () async {
      await serve((p) async {
        p.handshake();
        await p.waitRequest();
        p.send(windowUpdate(0, 0));
      });
      await failsCleanly(unary());
      expect(await clientGoAway(), protocolError);
    }, timeout: t20);

    test(
      'WINDOW_UPDATE of 0 on the stream: RST_STREAM PROTOCOL_ERROR',
      () async {
        await serve((p) async {
          p.handshake();
          final req = await p.waitRequest();
          p.send(windowUpdate(req.stream, 0));
        });
        await failsCleanly(unary());
        final peer = server.peers.first;
        await peer.waitFor((f) => f.type == Ft.rstStream);
        expect(peer.rstCodes.values, contains(protocolError));
      },
      timeout: t20,
    );

    test('connection window past 2^31-1: FLOW_CONTROL_ERROR', () async {
      await serve((p) async {
        p.handshake();
        await p.waitRequest();
        p.send(windowUpdate(0, 0x7fffffff));
      });
      await failsCleanly(unary());
      expect(await clientGoAway(), flowControlError);
    }, timeout: t20);

    test('stream window past 2^31-1: RST_STREAM FLOW_CONTROL_ERROR', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        p.send(windowUpdate(req.stream, 0x7fffffff));
      });
      await failsCleanly(unary());
      final peer = server.peers.first;
      await peer.waitFor((f) => f.type == Ft.rstStream);
      expect(peer.rstCodes.values, contains(flowControlError));
    }, timeout: t20);

    test(
      'DATA beyond the stream window (paused reader): FLOW_CONTROL_ERROR',
      () async {
        await serve(
          (p) async {
            p.handshake();
            final req = await p.waitRequest();
            p.send(
              frame(Ft.headers, Ff.endHeaders, req.stream, okResponseHeaders()),
            );
            // 70 000 bytes of messages into a 65 535-byte window.
            for (var i = 0; i < 7; i++) {
              p.send(
                frame(
                  Ft.data,
                  0,
                  req.stream,
                  grpcMessage(List.filled(9995, i)),
                ),
              );
            }
          },
          connection: const ConnectionOptions(
            initialWindowSize: 65535,
            connectTimeout: Duration(seconds: 2),
          ),
        );
        final sub = channel.serverStream(raw, const [1]).listen((_) {});
        sub.pause();
        final done = Completer<Object?>();
        sub
          ..onError((Object e) => done.isCompleted ? null : done.complete(e))
          ..onDone(() => done.isCompleted ? null : done.complete(null));
        // Errors are delivered on resume; give the data time to arrive first.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final peer = server.peers.first;
        await peer.waitFor(
          (f) => f.type == Ft.rstStream || f.type == Ft.goaway,
        );
        expect([
          ...peer.rstCodes.values,
          peer.goawayCode,
        ], contains(flowControlError));
        sub.resume();
        expect(
          await done.future.timeout(const Duration(seconds: 3)),
          isA<GrpcError>(),
        );
        await sub.cancel();
      },
      timeout: t20,
    );
  });

  group('misbehaving streams', () {
    test('RST_STREAM flood on closed streams is ignored cheaply', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        await p.requestEnd(req.stream);
        // 100 000 resets of the open stream's closed neighbours (stream ids
        // below the open one are none for the first call, so reset id 1
        // after answering stream 1, then serve stream 3).
        p.respondOk(req.stream, [
          [1],
        ]);
        final burst = [for (var i = 0; i < 10000; i++) ...rst(req.stream, 8)];
        for (var i = 0; i < 10; i++) {
          p.send(burst);
        }
        final req2 = await p.waitRequest(after: req.stream);
        await p.requestEnd(req2.stream);
        p.respondOk(req2.stream, [
          [2],
        ]);
      });
      expect(await unary(), [1]);
      final sw = Stopwatch()..start();
      expect(await unary(), [2]);
      expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
    }, timeout: t20);

    test('RST_STREAM on an idle stream: PROTOCOL_ERROR', () async {
      await serve((p) async {
        p.handshake();
        await p.waitRequest();
        p.send(rst(101, 8));
      });
      await failsCleanly(unary());
      expect(await clientGoAway(), protocolError);
    }, timeout: t20);

    test('PING flood while not reading: client memory stays bounded', () async {
      // RFC 9113 10.5: an endpoint MAY treat this as ENHANCE_YOUR_CALM.
      // The server never reads, so every PING ACK the client owes queues up
      // in the client; 1 000 000 PINGs = 17 MB of ACKs owed.
      await serve((p) async {
        p.handshake();
        await p.waitRequest();
        p.pauseReading();
        final burst = [
          for (var i = 0; i < 10000; i++) ...ping(u32(i) + u32(i)),
        ];
        for (var i = 0; i < 100 && !p.isClosed; i++) {
          p.send(burst);
          await p.flush();
        }
        p.resumeReading();
      }, deadline: const Duration(seconds: 8));
      final startRss = ProcessInfo.maxRss;
      final error = await failsCleanly(
        unary(),
        within: const Duration(seconds: 7),
      );
      // Memory bound (strict): the owed ACKs never pile up.
      expect(
        (ProcessInfo.maxRss - startRss) >> 20,
        lessThan(64),
        reason: 'peak RSS growth during the flood',
      );
      // The client's GOAWAY ENHANCE_YOUR_CALM sits unread in the paused
      // server's receive buffer; when the client then closes, the OS may
      // reset the connection and drop it (Linux does). Either the GOAWAY is
      // seen, or the reset won the race and the call failed cleanly.
      final code = await clientGoAway();
      if (code == null) {
        expect(
          {StatusCode.unavailable, StatusCode.resourceExhausted},
          contains(error.code),
          reason: 'no GOAWAY seen; call failed with $error',
        );
      } else {
        expect(code, enhanceYourCalm);
      }
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('PINGs are answered with the same payload', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        p.send(ping([1, 2, 3, 4, 5, 6, 7, 8]));
        final ack = await p.waitFor(
          (f) => f.type == Ft.ping && f.flags & Ff.ack != 0,
        );
        expect(ack.payload, [1, 2, 3, 4, 5, 6, 7, 8]);
        await p.requestEnd(req.stream);
        p.respondOk(req.stream, [
          [1],
        ]);
      });
      expect(await unary(), [1]);
    }, timeout: t20);

    test(
      'a second GOAWAY with a lower last-stream-id: the call is retried unprocessed',
      () async {
        await serve((p) async {
          p.handshake();
          if (server.connections == 1) {
            final req = await p.waitRequest();
            p.send(goaway(req.stream + 2, 0));
            p.send(goaway(0, 0)); // lower: stream 1 was never processed
            await p.flush();
            return;
          }
          final req = await p.waitRequest();
          await p.requestEnd(req.stream);
          p.respondOk(req.stream, [
            [4],
          ]);
        });
        expect(await unary(), [4]);
        expect(server.connections, 2);
      },
      timeout: t20,
    );

    test(
      'a later GOAWAY with a higher last-stream-id does not revive refused streams',
      () async {
        await serve((p) async {
          p.handshake();
          if (server.connections == 1) {
            final req = await p.waitRequest();
            p.send(goaway(0, 0));
            p.send(
              goaway(req.stream, 0),
            ); // must be ignored (only lower counts)
            await p.flush();
            // A late answer for the refused stream must not reach the caller.
            p.respondOk(req.stream, [
              [0xee],
            ]);
            return;
          }
          final req = await p.waitRequest();
          await p.requestEnd(req.stream);
          p.respondOk(req.stream, [
            [4],
          ]);
        });
        expect(await unary(), [4]);
      },
      timeout: t20,
    );

    test('PUSH_PROMISE with push disabled: PROTOCOL_ERROR', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        p.send(
          frame(Ft.pushPromise, Ff.endHeaders, req.stream, [
            ...u32(2),
            ...block([
              [':method', 'GET'],
              [':path', '/'],
            ]),
          ]),
        );
      });
      await failsCleanly(unary());
      expect(await clientGoAway(), protocolError);
    }, timeout: t20);

    test('DATA on a closed stream does not break the next call', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        await p.requestEnd(req.stream);
        p.respondOk(req.stream, [
          [1],
        ]);
        p.send(frame(Ft.data, 0, req.stream, grpcMessage([0xee])));
        final req2 = await p.waitRequest(after: req.stream);
        await p.requestEnd(req2.stream);
        p.respondOk(req2.stream, [
          [2],
        ]);
      });
      expect(await unary(), [1]);
      expect(await unary(), [2]);
    }, timeout: t20);

    test('HEADERS after END_STREAM do not break the next call', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        await p.requestEnd(req.stream);
        p.respondOk(req.stream, [
          [1],
        ]);
        p.send(
          frame(
            Ft.headers,
            Ff.endHeaders | Ff.endStream,
            req.stream,
            trailers(grpcStatus: '13'),
          ),
        );
        final req2 = await p.waitRequest(after: req.stream);
        await p.requestEnd(req2.stream);
        p.respondOk(req2.stream, [
          [2],
        ]);
      });
      expect(await unary(), [1]);
      expect(await unary(), [2]);
    }, timeout: t20);

    test(
      'HEADERS on a server-initiated (even) stream: PROTOCOL_ERROR',
      () async {
        await serve((p) async {
          p.handshake();
          await p.waitRequest();
          p.send(frame(Ft.headers, Ff.endHeaders, 2, okResponseHeaders()));
        });
        await failsCleanly(unary());
        expect(await clientGoAway(), protocolError);
      },
      timeout: t20,
    );
  });

  group('bad SETTINGS', () {
    for (final (name, settings, code) in [
      ('ENABLE_PUSH=1', {0x2: 1}, protocolError),
      ('ENABLE_PUSH=2', {0x2: 2}, protocolError),
      ('INITIAL_WINDOW_SIZE=2^31', {0x4: 0x80000000}, flowControlError),
      ('MAX_FRAME_SIZE=100', {0x5: 100}, protocolError),
      ('MAX_FRAME_SIZE=2^24', {0x5: 1 << 24}, protocolError),
    ]) {
      test('$name: connection error', () async {
        await serve((p) async {
          p.send(settingsFrame(settings));
        });
        await failsCleanly(
          unary(),
          codes: {StatusCode.unavailable, StatusCode.internal},
        );
        expect(await clientGoAway(), code);
      }, timeout: t20);
    }

    test(
      'INITIAL_WINDOW_SIZE change overflowing an open stream: FLOW_CONTROL_ERROR',
      () async {
        await serve((p) async {
          p.handshake();
          final req = await p.waitRequest();
          // Stream window to about 2^31-1, then INITIAL_WINDOW_SIZE to
          // 2^31-1: the stream window overflows (RFC 9113 6.9.2).
          p.send(windowUpdate(req.stream, 0x7fffffff - 65535));
          p.send(settingsFrame({0x4: 0x7fffffff}));
        });
        await failsCleanly(unary());
      },
      timeout: t20,
    );

    test(
      'MAX_CONCURRENT_STREAMS=0 then raised: waiting calls go out',
      () async {
        await serve((p) async {
          p.handshake({0x3: 0});
          await Future<void>.delayed(const Duration(milliseconds: 200));
          expect(p.received.where((f) => f.type == Ft.headers), isEmpty);
          p.send(settingsFrame({0x3: 10}));
          final req = await p.waitRequest();
          await p.requestEnd(req.stream);
          p.respondOk(req.stream, [
            [3],
          ]);
        });
        expect(await unary(), [3]);
      },
      timeout: t20,
    );

    test(
      'a server that never sends SETTINGS: unavailable at connect timeout',
      () async {
        await serve(
          (p) async {},
          connection: const ConnectionOptions(
            connectTimeout: Duration(seconds: 1),
          ),
        );
        await failsCleanly(
          unary(),
          codes: {StatusCode.unavailable},
          within: const Duration(seconds: 3),
        );
      },
      timeout: t20,
    );
  });

  group('truncated and slow frames', () {
    test('truncated frame then close: unavailable', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        p.send(
          frame(
            Ft.headers,
            Ff.endHeaders,
            req.stream,
            okResponseHeaders(),
          ).sublist(0, 5),
        );
        await p.flush();
        await p.close();
      });
      await failsCleanly(
        unary(),
        codes: {StatusCode.unavailable, StatusCode.internal},
      );
    }, timeout: t20);

    test(
      'slow drip of a valid answer (1 byte / 5 ms) still succeeds',
      () async {
        await serve((p) async {
          p.handshake();
          final req = await p.waitRequest();
          await p.requestEnd(req.stream);
          final bytes = [
            ...frame(
              Ft.headers,
              Ff.endHeaders,
              req.stream,
              okResponseHeaders(),
            ),
            ...frame(Ft.data, 0, req.stream, grpcMessage([7, 7])),
            ...frame(
              Ft.headers,
              Ff.endHeaders | Ff.endStream,
              req.stream,
              trailers(),
            ),
          ];
          for (final b in bytes) {
            p.send([b]);
            await p.flush();
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
        }, deadline: const Duration(seconds: 10));
        expect(await unary(), [7, 7]);
      },
      timeout: t20,
    );

    test(
      'slowloris (one byte a second of an endless frame): the deadline ends it',
      () async {
        await serve((p) async {
          p.handshake();
          final req = await p.waitRequest();
          final f = frame(
            Ft.headers,
            Ff.endHeaders,
            req.stream,
            List.filled(16000, 0x82),
          );
          for (final b in f) {
            if (p.isClosed) return;
            p.send([b]);
            await p.flush();
            await Future<void>.delayed(const Duration(seconds: 1));
          }
        }, deadline: const Duration(seconds: 1));
        await expectLater(
          unary(),
          throwsA(
            isA<GrpcError>().having(
              (e) => e.code,
              'code',
              StatusCode.deadlineExceeded,
            ),
          ),
        );
      },
      timeout: t20,
    );
  });

  group('TLS', () {
    test('a TLS server without the h2 ALPN: unavailable', () async {
      final ctx = SecurityContext()
        ..useCertificateChainBytes(testCertificate.codeUnits)
        ..usePrivateKeyBytes(testPrivateKey.codeUnits)
        ..setAlpnProtocols(['http/1.1'], true);
      server = await HostileServer.startTls((p) async {}, ctx);
      final client = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(testCaCertificate.codeUnits);
      channel = Http2Channel(
        '127.0.0.1',
        port: server.port,
        security: ChannelSecurity.tls(context: client),
        connection: fastConnection,
        options: const CallOptions(timeout: Duration(seconds: 4)),
      );
      await failsCleanly(unary(), codes: {StatusCode.unavailable});
    }, timeout: t20);
  });

  group('gRPC-level faults', () {
    Future<void> answer(
      List<int> head,
      List<List<int>> dataFrames,
      List<int>? tail,
    ) => serve((p) async {
      p.handshake();
      final req = await p.waitRequest();
      await p.requestEnd(req.stream);
      p.send(
        frame(
          Ft.headers,
          Ff.endHeaders |
              (dataFrames.isEmpty && tail == null ? Ff.endStream : 0),
          req.stream,
          head,
        ),
      );
      for (final d in dataFrames) {
        p.send(frame(Ft.data, 0, req.stream, d));
      }
      if (tail != null) {
        p.send(
          frame(Ft.headers, Ff.endHeaders | Ff.endStream, req.stream, tail),
        );
      }
    });

    test(
      'length prefix above maxReceiveMessageBytes: resourceExhausted at once',
      () async {
        // Prefix says 64 MiB; only 10 bytes follow and the stream stays open.
        await answer(okResponseHeaders(), [
          grpcMessage(List.filled(10, 1), lengthOverride: 64 << 20),
        ], null);
        await failsCleanly(unary(), codes: {StatusCode.resourceExhausted});
      },
      timeout: t20,
    );

    test(
      'a whole 5 MiB uncompressed message (limit 4 MiB): resourceExhausted',
      () async {
        final big = Uint8List(5 << 20);
        await serve(
          (p) async {
            p.handshake();
            final req = await p.waitRequest();
            await p.requestEnd(req.stream);
            p.send(
              frame(Ft.headers, Ff.endHeaders, req.stream, okResponseHeaders()),
            );
            final msg = grpcMessage(big);
            for (var at = 0; at < msg.length && !p.isClosed; at += 16384) {
              final end = at + 16384 < msg.length ? at + 16384 : msg.length;
              p.send(frame(Ft.data, 0, req.stream, msg.sublist(at, end)));
              if (at % (1 << 20) == 0) await p.flush();
            }
            p.send(
              frame(
                Ft.headers,
                Ff.endHeaders | Ff.endStream,
                req.stream,
                trailers(),
              ),
            );
          },
          connection: const ConnectionOptions(
            initialWindowSize: 16 << 20,
            connectTimeout: Duration(seconds: 2),
          ),
        );
        await failsCleanly(unary(), codes: {StatusCode.resourceExhausted});
      },
      timeout: t20,
    );

    test('compressed flag without grpc-encoding: internal', () async {
      await answer(okResponseHeaders(), [
        grpcMessage([1, 2], compressed: true),
      ], trailers());
      await failsCleanly(unary(), codes: {StatusCode.internal});
    }, timeout: t20);

    test('corrupt gzip body: internal', () async {
      await answer(
        block([
          [':status', '200'],
          ['content-type', 'application/grpc'],
          ['grpc-encoding', 'gzip'],
        ]),
        [
          grpcMessage([
            0x1f,
            0x8b,
            8,
            0,
            1,
            2,
            3,
            4,
            5,
            6,
            7,
          ], compressed: true),
        ],
        trailers(),
      );
      await failsCleanly(unary(), codes: {StatusCode.internal});
    }, timeout: t20);

    test('unknown grpc-encoding: unimplemented', () async {
      await answer(
        block([
          [':status', '200'],
          ['content-type', 'application/grpc'],
          ['grpc-encoding', 'zstd'],
        ]),
        [
          grpcMessage([1], compressed: true),
        ],
        trailers(),
      );
      await failsCleanly(unary(), codes: {StatusCode.unimplemented});
    }, timeout: t20);

    test('missing grpc-status: unknown', () async {
      await answer(okResponseHeaders(), [
        grpcMessage([1]),
      ], trailers(grpcStatus: null));
      await failsCleanly(unary(), codes: {StatusCode.unknown});
    }, timeout: t20);

    test('non-numeric grpc-status: unknown', () async {
      await answer(okResponseHeaders(), [
        grpcMessage([1]),
      ], trailers(grpcStatus: 'OK'));
      await failsCleanly(unary(), codes: {StatusCode.unknown});
    }, timeout: t20);

    test('out-of-range grpc-status (99, -1): unknown', () async {
      for (final s in ['99', '-1', '17']) {
        await answer(okResponseHeaders(), const [], trailers(grpcStatus: s));
        await failsCleanly(unary(), codes: {StatusCode.unknown});
        await channel.terminate();
        await server.close();
      }
      await answer(okResponseHeaders(), const [], trailers());
    }, timeout: t20);

    test(
      'trailers-only (END_STREAM on HEADERS) followed by a body: no message, no crash',
      () async {
        await serve((p) async {
          p.handshake();
          final req = await p.waitRequest();
          await p.requestEnd(req.stream);
          p.send(
            frame(
              Ft.headers,
              Ff.endHeaders | Ff.endStream,
              req.stream,
              block([
                [':status', '200'],
                ['content-type', 'application/grpc'],
                ['grpc-status', '0'],
              ]),
            ),
          );
          p.send(frame(Ft.data, 0, req.stream, grpcMessage([1])));
          p.send(
            frame(
              Ft.headers,
              Ff.endHeaders | Ff.endStream,
              req.stream,
              trailers(),
            ),
          );
        });
        await failsCleanly(unary(), codes: {StatusCode.internal});
      },
      timeout: t20,
    );

    test('HTTP 200 with content-type text/html: unknown', () async {
      await answer(
        okResponseHeaders(contentType: 'text/html'),
        [List.filled(5, 0)], // a body the deframer could parse
        block([
          ['x', 'y'],
        ]),
      );
      await failsCleanly(unary(), codes: {StatusCode.unknown});
    }, timeout: t20);

    test(
      'HTTP 200 text/html with grpc-status 0 is still not a success',
      () async {
        await answer(
          okResponseHeaders(contentType: 'text/html'),
          [
            grpcMessage([1]),
          ],
          trailers(),
        );
        await failsCleanly(unary(), codes: {StatusCode.unknown});
      },
      timeout: t20,
    );

    test('HTTP 503 without grpc-status: unavailable', () async {
      await answer(
        block([
          [':status', '503'],
          ['content-type', 'text/plain'],
        ]),
        const [],
        null,
      );
      await failsCleanly(unary(), codes: {StatusCode.unavailable});
    }, timeout: t20);

    test('message flags with reserved bits: internal', () async {
      await answer(okResponseHeaders(), [
        [0x80, 0, 0, 0, 1, 9],
      ], trailers());
      await failsCleanly(unary(), codes: {StatusCode.internal});
    }, timeout: t20);

    test('stream ends inside a message: internal', () async {
      await answer(okResponseHeaders(), [
        [0, 0, 0, 0, 10, 1, 2],
      ], trailers());
      await failsCleanly(unary(), codes: {StatusCode.internal});
    }, timeout: t20);
  });

  group('client-side faults', () {
    test('cancel after the first of two messages in one DATA frame', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        await p.requestEnd(req.stream);
        p.send(
          frame(Ft.headers, Ff.endHeaders, req.stream, okResponseHeaders()),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        p.send(
          frame(Ft.data, 0, req.stream, [
            ...grpcMessage([1]),
            ...grpcMessage([2]),
          ]),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        p.send(
          frame(
            Ft.headers,
            Ff.endHeaders | Ff.endStream,
            req.stream,
            trailers(),
          ),
        );
        final req2 = await p.waitRequest(after: req.stream);
        await p.requestEnd(req2.stream);
        p.respondOk(req2.stream, [
          [3],
        ]);
      });
      final errors = <Object>[];
      final first = await runZonedGuarded(
        () => channel.serverStream(raw, [0]).first,
        (e, _) => errors.add(e),
      );
      expect(first, [1]);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(errors, isEmpty);
      // The framing stayed in sync: the connection still works.
      expect(await unary(), [3]);
      expect(await clientGoAway(), isNull);
    }, timeout: t20);

    test('grpc-message with a bare % stays as it is', () async {
      await serve((p) async {
        p.handshake();
        final req = await p.waitRequest();
        await p.requestEnd(req.stream);
        p.respondOk(
          req.stream,
          [],
          trailerBlock: trailers(grpcStatus: '2', message: '100% done %+4'),
        );
      });
      final e = await failsCleanly(unary(), codes: {StatusCode.unknown});
      expect(e.message, '100% done %+4');
    }, timeout: t20);

    test(
      'metadata value outside printable ASCII: internal, nothing sent',
      () async {
        await serve((p) async {
          p.handshake();
        });
        for (final value in ['a\u010Ab', 'a\u5400c', 'a\r\nb']) {
          final e = await failsCleanly(
            channel.unary<List<int>, List<int>>(raw, [
              1,
            ], options: CallOptions(metadata: {'x-name': value})),
            codes: {StatusCode.internal},
          );
          expect(e.message, contains('x-name'));
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
        for (final peer in server.peers) {
          expect(peer.received.where((f) => f.type == Ft.headers), isEmpty);
        }
      },
      timeout: t20,
    );
  });
}
