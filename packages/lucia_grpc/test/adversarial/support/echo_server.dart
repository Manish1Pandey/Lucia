// A minimal, well-behaved HTTP/2 echo server for the resource tests, built
// on the hostile server's frame plumbing. It answers each stream with the
// request's gRPC bytes echoed back, gives back flow-control credit, and
// counts the streams it has open.
import 'dart:async';

import 'hostile_server.dart';

final class EchoServer {
  EchoServer._(this.server);

  final HostileServer server;

  /// Streams whose request started and whose answer was not sent yet.
  final Set<int> open = {};

  /// Streams the client reset, with their codes.
  final Map<int, int> resets = {};

  /// Requests fully received.
  int requests = 0;

  /// When set, requests are held until this many are waiting, then all are
  /// answered (proves they were concurrent).
  int? holdUntil;

  /// When true, requests are never answered.
  bool silent = false;

  final List<(H2Peer, int, List<int>)> _held = [];

  int get port => server.port;

  static Future<EchoServer> start({
    int maxConcurrentStreams = 0x7fffffff,
  }) async {
    late EchoServer echo;
    final server = await HostileServer.start((p) async {
      p.handshake({0x3: maxConcurrentStreams, 0x4: 0x7fffffff >> 1});
      // A big connection window for the client's requests.
      p.send(windowUpdate(0, 1 << 30));
      final bodies = <int, List<int>>{};
      p.frames.listen((f) {
        switch (f.type) {
          case Ft.headers:
            if (!bodies.containsKey(f.stream)) {
              bodies[f.stream] = [];
              echo.open.add(f.stream);
            }
            if (f.flags & Ff.endStream != 0) echo._answer(p, f.stream, bodies);
          case Ft.data:
            bodies[f.stream]?.addAll(f.payload);
            if (f.payload.isNotEmpty) p.send(windowUpdate(0, f.payload.length));
            if (f.flags & Ff.endStream != 0) echo._answer(p, f.stream, bodies);
          case Ft.rstStream:
            echo.resets[f.stream] =
                (f.payload[0] << 24) |
                (f.payload[1] << 16) |
                (f.payload[2] << 8) |
                f.payload[3];
            echo.open.remove(f.stream);
            bodies.remove(f.stream);
            echo._held.removeWhere((h) => h.$2 == f.stream);
          case Ft.settings:
            if (f.flags & Ff.ack == 0)
              p.send(settingsFrame(const {}, ack: true));
          case Ft.ping:
            if (f.flags & Ff.ack == 0) p.send(ping(f.payload, ack: true));
        }
      });
    });
    echo = EchoServer._(server);
    return echo;
  }

  void _answer(H2Peer p, int stream, Map<int, List<int>> bodies) {
    final body = bodies.remove(stream) ?? const [];
    requests++;
    if (silent) return;
    final hold = holdUntil;
    if (hold != null) {
      _held.add((p, stream, body));
      if (_held.length >= hold) {
        for (final (peer, s, b) in _held) {
          _send(peer, s, b);
        }
        _held.clear();
      }
      return;
    }
    _send(p, stream, body);
  }

  void _send(H2Peer p, int stream, List<int> grpcBytes) {
    p.send(frame(Ft.headers, Ff.endHeaders, stream, okResponseHeaders()));
    // The request bytes are already gRPC-framed: echo them as they are.
    p.send(frame(Ft.data, 0, stream, grpcBytes));
    p.send(frame(Ft.headers, Ff.endHeaders | Ff.endStream, stream, trailers()));
    open.remove(stream);
  }

  Future<void> close() => server.close();
}

/// Counts the timers created in a zone that are still pending.
final class TimerTracker {
  final List<Timer> _timers = [];

  int get pending => _timers.where((t) => t.isActive).length;

  /// Runs [body] with every timer it (transitively) creates tracked.
  R run<R>(R Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, f) {
        final t = parent.createTimer(zone, duration, f);
        _timers.add(t);
        return t;
      },
      createPeriodicTimer: (self, parent, zone, duration, f) {
        final t = parent.createPeriodicTimer(zone, duration, f);
        _timers.add(t);
        return t;
      },
    ),
  );

  void forgetFinished() => _timers.removeWhere((t) => !t.isActive);
}
