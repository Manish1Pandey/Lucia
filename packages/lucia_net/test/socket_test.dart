// FR-51: NetSocket against a local dart:io WebSocket server.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';

class Price {
  Price(this.symbol, this.value);
  factory Price.fromJson(Map<String, dynamic> json) =>
      Price(json['symbol'] as String, (json['value'] as num).toDouble());
  final String symbol;
  final double value;
}

/// A store that opens a socket inside a restartable task.
class Live extends Store<int> {
  Live(this.net) : super(0);
  final Net net;
  NetSocket? socket;
  Future<void> watch() => restartable(watch, () async {
    socket = net.socket('/ws');
    await Future<void>.delayed(const Duration(days: 1));
  });
}

/// A store that keeps a socket in a field with own().
class Feed extends Store<int> {
  Feed(Net net) : super(0) {
    socket = own(net.socket('/ws'));
  }
  late final NetSocket socket;
}

/// A WebSocket server that echoes, records what it got, and can drop or
/// close its connections.
class EchoServer {
  late HttpServer _server;
  final List<WebSocket> sockets = [];
  final List<Object> received = [];
  final List<Map<String, String?>> handshakes = [];
  final List<int?> closeCodes = [];
  int connections = 0;
  bool refuse = false;
  StreamController<void> connected = StreamController<void>.broadcast();

  int get port => _server.port;
  String get base => 'http://127.0.0.1:$port';

  Future<void> start([int port = 0]) async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server.listen((request) async {
      if (refuse) {
        request.response.statusCode = 403;
        await request.response.close();
        return;
      }
      handshakes.add({
        'authorization': request.headers.value('authorization'),
        'x-app': request.headers.value('x-app'),
        'path': request.uri.toString(),
      });
      final ws = await WebSocketTransformer.upgrade(request);
      connections++;
      sockets.add(ws);
      connected.add(null);
      ws.listen(
        (message) {
          received.add(message as Object);
          ws.add(message);
        },
        onDone: () {
          closeCodes.add(ws.closeCode);
          sockets.remove(ws);
        },
      );
    });
  }

  /// Stops listening and drops every connection (upgraded sockets are no
  /// longer the server's, so they are closed one by one).
  Future<void> stop() async {
    await _server.close(force: true);
    for (final ws in [...sockets]) {
      await ws.close(1001, 'server stopped');
    }
  }
}

Future<void> until(bool Function() ok, [String what = 'condition']) async {
  for (var i = 0; i < 400; i++) {
    if (ok()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('timed out waiting for $what');
}

const fast = RetryPolicy(times: 1000, delay: Duration(milliseconds: 20));

void main() {
  late EchoServer server;

  setUp(() async {
    Lucia.logger = Logger(level: LogLevel.off);
    server = EchoServer();
    await server.start();
  });

  tearDown(() async {
    await server.stop();
  });

  test('connects, echoes text and binary, and reports its state', () async {
    final net = Net(baseUrl: server.base);
    final socket = net.socket('/ws', reconnect: fast);
    expect(socket.url.scheme, 'ws');
    expect(socket.state.state, SocketState.connecting);
    final states = <SocketState>[];
    socket.state.addListener(() => states.add(socket.state.peek));
    final got = <Object>[];
    socket.messages.listen(got.add);
    await until(() => socket.state.peek == SocketState.open, 'open');
    socket.send('hello');
    socket.send(Uint8List.fromList([1, 2, 3]));
    await until(() => got.length == 2, 'echo');
    expect(got[0], 'hello');
    expect(got[1], [1, 2, 3]);
    expect(states, [SocketState.open]);
    await socket.close();
    expect(socket.state.peek, SocketState.closed);
    expect(socket.isClosed, isTrue);
    await until(() => server.closeCodes.isNotEmpty, 'server close');
    expect(server.closeCodes, [1000]);
    net.close();
  });

  test('typed JSON messages and sendJson', () async {
    final net = Net(baseUrl: server.base);
    final socket = net.socket('/ws', reconnect: fast);
    final prices = <Price>[];
    final errors = <Object>[];
    socket.typed(Price.fromJson).listen(prices.add, onError: errors.add);
    socket.sendJson({'symbol': 'BTC', 'value': 101.5});
    socket.send('not json');
    socket.sendJson([1, 2]);
    socket.sendJson({'symbol': 'ETH', 'value': 7});
    await until(() => prices.length == 2 && errors.length == 2, 'typed');
    expect(prices.map((p) => '${p.symbol}=${p.value}'), [
      'BTC=101.5',
      'ETH=7.0',
    ]);
    expect(errors[0], isA<FormatException>());
    expect(errors[1], isA<FormatException>());
    socket.dispose();
    net.close();
  });

  test('messages sent before the connect wait and go out in order', () async {
    final net = Net(baseUrl: server.base);
    final socket = net.socket('/ws', reconnect: fast, queueLimit: 3);
    for (var i = 0; i < 5; i++) {
      socket.send('m$i');
    }
    await until(() => server.received.length == 3, 'queued messages');
    // The queue keeps the newest queueLimit messages.
    expect(server.received, ['m2', 'm3', 'm4']);
    socket.dispose();
    net.close();
  });

  test('reconnects with backoff after the server drops it', () async {
    final net = Net(baseUrl: server.base);
    final socket = net.socket('/ws', reconnect: fast);
    final got = <Object>[];
    socket.messages.listen(got.add);
    await until(() => socket.state.peek == SocketState.open, 'open');
    final states = <SocketState>[];
    socket.state.addListener(() => states.add(socket.state.peek));
    await server.sockets.single.close(1001, 'going away');
    await until(() => server.connections == 2, 'reconnect');
    await until(() => socket.state.peek == SocketState.open, 'open again');
    expect(states, [SocketState.reconnecting, SocketState.open]);
    expect(socket.lastError, isNull);
    socket.send('after');
    await until(() => got.contains('after'), 'echo after reconnect');
    // A second drop reconnects again.
    await server.sockets.single.close(1001);
    await until(() => server.connections == 3, 'second reconnect');
    socket.dispose();
    net.close();
  });

  test('reconnects to a server that comes back on the same port', () async {
    final net = Net(baseUrl: server.base);
    final socket = net.socket('/ws', reconnect: fast);
    await until(() => socket.state.peek == SocketState.open, 'open');
    final port = server.port;
    await server.stop();
    await until(
      () => socket.state.peek == SocketState.reconnecting,
      'reconnecting',
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(socket.lastError, isA<Object>());
    server = EchoServer();
    await server.start(port);
    await until(() => socket.state.peek == SocketState.open, 'back');
    socket.dispose();
    net.close();
  });

  test('stops when the policy rejects the close code', () async {
    final net = Net(baseUrl: server.base);
    final socket = net.socket(
      '/ws',
      reconnect: RetryPolicy(
        times: 10,
        delay: const Duration(milliseconds: 10),
        when: (e) => e is! NetSocketClosed || e.code != 4001,
      ),
    );
    var done = false;
    socket.messages.listen(null, onDone: () => done = true);
    await until(() => socket.state.peek == SocketState.open, 'open');
    await server.sockets.single.close(4001, 'signed out');
    await until(() => socket.state.peek == SocketState.closed, 'closed');
    expect(
      socket.lastError,
      isA<NetSocketClosed>()
          .having((e) => e.code, 'code', 4001)
          .having((e) => e.reason, 'reason', 'signed out'),
    );
    await until(() => done, 'messages done');
    expect(server.connections, 1);
    expect(() => socket.send('x'), throwsStateError);
    net.close();
  });

  test('gives up after the policy\'s attempts on a refusing server', () async {
    server.refuse = true;
    final net = Net(baseUrl: server.base);
    final socket = net.socket(
      '/ws',
      reconnect: const RetryPolicy(times: 2, delay: Duration(milliseconds: 10)),
    );
    await until(() => socket.state.peek == SocketState.closed, 'gave up');
    expect(socket.lastError, isA<NetOffline>());
    net.close();
  });

  test('the wait between attempts doubles and is capped', () async {
    server.refuse = true;
    final net = Net(baseUrl: server.base);
    final clock = Stopwatch()..start();
    final socket = net.socket(
      '/ws',
      reconnect: const RetryPolicy(times: 4, delay: Duration(milliseconds: 40)),
      maxDelay: const Duration(milliseconds: 100),
      reconnectJitter: 0,
    );
    await until(() => socket.state.peek == SocketState.closed, 'gave up');
    // 40 + 80 + 100 + 100 ms of waits.
    expect(clock.elapsedMilliseconds, greaterThanOrEqualTo(320));
    expect(clock.elapsedMilliseconds, lessThan(3000));
    net.close();
  });

  test('headers and interceptors run before every connect', () async {
    var token = 'one';
    final net = Net(
      baseUrl: '${server.base}/api',
      headers: {'X-App': 'shop'},
      interceptors: [AuthInterceptor(token: () async => token)],
    );
    final socket = net.socket('live', query: {'room': 7}, reconnect: fast);
    await until(() => socket.state.peek == SocketState.open, 'open');
    token = 'two';
    await server.sockets.single.close(1001);
    await until(() => server.connections == 2, 'reconnect');
    expect(server.handshakes.map((h) => h['authorization']), [
      'Bearer one',
      'Bearer two',
    ]);
    expect(server.handshakes.first['x-app'], 'shop');
    expect(server.handshakes.first['path'], '/api/live?room=7');
    socket.dispose();
    net.close();
  });

  test('a full ws:// URL is used as given', () async {
    final net = Net(baseUrl: 'https://elsewhere.invalid');
    final socket = net.socket(
      'ws://127.0.0.1:${server.port}/direct',
      reconnect: fast,
    );
    await until(() => socket.state.peek == SocketState.open, 'open');
    expect(server.handshakes.single['path'], '/direct');
    expect(
      Net(baseUrl: 'https://api.shop.dev').socket('/x').url.toString(),
      startsWith('wss://api.shop.dev/x'),
    );
    socket.dispose();
    net.close();
  });

  test(
    'closed when the store task restarts or the store is disposed',
    () async {
      final net = Net(baseUrl: server.base);
      final live = Live(net);
      unawaited(live.watch());
      await until(() => server.connections == 1, 'first');
      final first = live.socket!;
      unawaited(live.watch());
      await until(() => first.isClosed, 'closed on restart');
      await until(() => server.connections == 2, 'second');
      final second = live.socket!;
      live.dispose();
      await until(() => second.isClosed, 'closed on dispose');
      await until(() => server.closeCodes.length == 2, 'server saw closes');
      expect(server.closeCodes, [1000, 1000]);

      final feed = Feed(net);
      await until(() => feed.socket.state.peek == SocketState.open, 'feed');
      feed.dispose();
      await until(() => feed.socket.isClosed, 'owned socket closed');
      net.close();
    },
  );

  test('send rejects other types', () async {
    final net = Net(baseUrl: server.base);
    final socket = net.socket('/ws', reconnect: fast);
    expect(() => socket.send(42), throwsArgumentError);
    socket.dispose();
    net.close();
  });
  test('close() from a listener when the socket turns open raises no '
      'uncaught error', () async {
    final errors = <Object>[];
    final net = Net(baseUrl: server.base);
    late NetSocket socket;
    await runZonedGuarded(() async {
      socket = net.socket('/ws', reconnect: fast);
      socket.state.addListener(() {
        if (socket.state.peek == SocketState.open) unawaited(socket.close());
      });
      await until(() => socket.isClosed, 'closed from open listener');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }, (error, _) => errors.add(error));
    expect(errors, isEmpty);
    expect(socket.state.peek, SocketState.closed);
    net.close();
  });
}
