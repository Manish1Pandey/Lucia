import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:lucia/lucia.dart';

import 'errors.dart';
import 'socket_channel.dart';
import 'socket_io.dart' if (dart.library.js_interop) 'socket_web.dart';

/// Where a [NetSocket] is.
enum SocketState {
  /// Opening the first connection.
  connecting,

  /// Connected: messages flow both ways.
  open,

  /// The connection was lost; waiting before the next attempt, or opening
  /// it again.
  reconnecting,

  /// Closed for good: by [NetSocket.close] or [NetSocket.dispose], or
  /// because the reconnect policy gave up.
  closed,
}

/// The server closed a [NetSocket]'s connection. Given to the reconnect
/// policy's `when` (with `NetOffline` for a connection that could not be
/// opened), so a policy can stop on some codes:
///
/// ```dart
/// RetryPolicy(when: (e) => e is! NetSocketClosed || e.code != 4001)
/// ```
final class NetSocketClosed implements Exception {
  /// Creates the error.
  const NetSocketClosed(this.url, this.code, this.reason);

  /// The socket's URL.
  final Uri url;

  /// The close code the server sent (1000 for a normal close), or null
  /// when the connection dropped without one.
  final int? code;

  /// The close reason the server sent, or null.
  final String? reason;

  @override
  String toString() =>
      'NetSocketClosed: $url closed${code == null ? '' : ' with $code'}'
      '${reason == null || reason!.isEmpty ? '' : ' ($reason)'}';
}

/// A WebSocket that reconnects by itself (FR-51), made by `Net.socket`.
///
/// ```dart
/// final live = net.socket('/live');
/// Watch((c) => Text('${live.state.state}'));      // connecting, open, ...
/// live.typed(Price.fromJson).listen(prices.add);  // JSON objects as models
/// live.sendJson({'subscribe': 'BTC'});            // queued until open
/// live.dispose();                                 // or own() it in a store
/// ```
///
/// - [state] is a Lucia store: read it in a `Watch` to show "reconnecting".
/// - Lost connections are opened again with the reconnect policy's waits
///   (doubling, capped at `maxDelay`, then spread by ±`reconnectJitter` so
///   many clients do not come back at the same moment); the count starts
///   over once a connection has stayed up for `stableAfter`. A server close
///   code the policy's `when` rejects, or running out of attempts, ends in
///   [SocketState.closed].
/// - Use `wss://` for anything authenticated: on `ws://` the headers (a
///   bearer token, cookies) go over the network in clear text. A `ws://`
///   URL to a host other than this machine with such headers logs a
///   warning.
/// - On `dart:io` there is no limit on the size of one incoming message;
///   connect only to servers you trust with that.
/// - Messages sent while not connected wait in order and go out on the next
///   connect (at most `queueLimit`; the oldest are dropped past it).
/// - Created inside a store task, it is closed when the task restarts or
///   the store is disposed; in a store field, wrap it in `own(...)`.
final class NetSocket implements Disposable {
  /// Opens a socket to [url]. Prefer `Net.socket`, which joins the base
  /// URL and adds the client's headers and interceptors.
  ///
  /// [headersForConnect] runs before every connect (the first and each
  /// reconnect) and adds its headers to [headers]: a fresh auth token, for
  /// one. [pingInterval] keeps idle connections alive and finds dead ones
  /// (not on web, where the browser decides; nor headers there).
  /// [reconnectJitter] (0 to 1) spreads each reconnect wait by up to that
  /// share either way; [stableAfter] is how long a connection must stay up
  /// before the attempt count starts over (a server that accepts and drops
  /// at once still runs out the policy's attempts).
  NetSocket(
    this.url, {
    Iterable<String>? protocols,
    Map<String, String> headers = const {},
    RetryPolicy reconnect = defaultReconnect,
    Duration maxDelay = const Duration(seconds: 30),
    Duration connectTimeout = const Duration(seconds: 15),
    Duration? pingInterval = const Duration(seconds: 20),
    int queueLimit = 1000,
    double reconnectJitter = 0.5,
    Duration stableAfter = const Duration(seconds: 5),
    String tag = 'net',
    FutureOr<Map<String, String>> Function()? headersForConnect,
  }) : assert(reconnectJitter >= 0 && reconnectJitter <= 1),
       _protocols = protocols?.toList(),
       _headers = headers,
       _headersForConnect = headersForConnect,
       _reconnect = reconnect,
       _maxDelay = maxDelay,
       _connectTimeout = connectTimeout,
       _pingInterval = pingInterval,
       _queueLimit = queueLimit,
       _jitter = reconnectJitter,
       _stableAfter = stableAfter.inMicroseconds,
       _tag = tag,
       _connector = connectSocket {
    _removeRunListener = onRunCancel(dispose);
    _connect();
  }

  /// The reconnect policy when none is given: keep trying, from 500 ms.
  static const defaultReconnect = RetryPolicy(
    times: 1 << 30,
    delay: Duration(milliseconds: 500),
  );

  /// The `ws://` or `wss://` URL.
  final Uri url;

  final List<String>? _protocols;
  final Map<String, String> _headers;
  final FutureOr<Map<String, String>> Function()? _headersForConnect;
  final RetryPolicy _reconnect;
  final Duration _maxDelay;
  final Duration _connectTimeout;
  final Duration? _pingInterval;
  final int _queueLimit;
  final double _jitter;
  final int _stableAfter;
  final String _tag;
  static final Random _random = Random();
  static final Stopwatch _clock = Stopwatch()..start();

  /// When the current connection opened, in [_clock] microseconds.
  int? _openedAt;
  bool _warnedClearText = false;
  final Future<SocketChannel> Function(
    Uri url, {
    required Iterable<String>? protocols,
    required Map<String, String> headers,
    required Duration? pingInterval,
    required Duration connectTimeout,
  })
  _connector;

  final Cell<SocketState> _state = Cell(
    SocketState.connecting,
    label: 'NetSocket.state',
  );
  final StreamController<Object> _messages = StreamController<Object>.broadcast(
    sync: true,
  );
  final List<Object> _queue = [];
  SocketChannel? _channel;
  StreamSubscription<Object>? _subscription;
  Timer? _retryTimer;
  void Function()? _removeRunListener;
  int _failures = 0;
  bool _closed = false;
  Object? _lastError;

  /// Where the socket is; a Lucia store, so a `Watch` that reads
  /// `state.state` rebuilds on changes.
  Readable<SocketState> get state => _state;

  /// Every message as it arrives: `String` for text, `Uint8List` for
  /// binary. A broadcast stream that carries on across reconnects and is
  /// done once the socket is closed for good.
  Stream<Object> get messages => _messages.stream;

  /// Text messages decoded as JSON. A message that is not JSON is reported
  /// as an error event (the stream carries on).
  Stream<Object?> get json => _messages.stream
      .where((m) => m is String)
      .map((m) => jsonDecode(m as String));

  /// Text messages decoded as JSON objects and turned into models with
  /// [as]; a message that is not a JSON object is an error event.
  Stream<T> typed<T>(T Function(Map<String, dynamic> json) as) =>
      json.map((value) {
        if (value is Map<String, dynamic>) return as(value);
        if (value is Map) return as(value.cast<String, dynamic>());
        throw FormatException('Not a JSON object: $value');
      });

  /// Why the last connection failed or ended, or null.
  Object? get lastError => _lastError;

  /// Whether the socket is closed for good.
  bool get isClosed => _closed;

  /// The same as [isClosed].
  bool get isDisposed => _closed;

  /// Sends [message]: a `String` (text) or `List<int>` (binary). While not
  /// connected it waits in a queue and goes out on the next connect.
  /// Throws a [StateError] once the socket is closed.
  void send(Object message) {
    if (message is! String && message is! List<int>) {
      throw ArgumentError.value(message, 'message', 'a String or List<int>');
    }
    if (_closed) throw StateError('The socket to $url is closed.');
    final channel = _channel;
    if (channel != null && _state.peek == SocketState.open) {
      channel.send(message);
      return;
    }
    // A limit of 0 (or less) keeps nothing while offline: drop the message.
    if (_queueLimit <= 0) return;
    while (_queue.length >= _queueLimit) {
      _queue.removeAt(0);
    }
    _queue.add(message);
  }

  /// Sends [value] encoded as JSON text.
  void sendJson(Object? value) => send(jsonEncode(value));

  /// Closes the socket for good with [code] and [reason]; no reconnects.
  /// Safe to call more than once.
  Future<void> close([int code = 1000, String? reason]) async {
    if (_closed) return;
    _closed = true;
    _removeRunListener?.call();
    _removeRunListener = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _queue.clear();
    final channel = _channel;
    _channel = null;
    _state.set(SocketState.closed);
    if (channel != null) {
      try {
        await channel.close(code, reason);
      } on Object {
        // Closing a connection that already failed: nothing to release.
      }
    }
    await _subscription?.cancel();
    _subscription = null;
    await _messages.close();
    _state.dispose();
  }

  /// Closes the socket (normal close, code 1000).
  @override
  void dispose() => unawaited(close());

  Future<void> _connect() async {
    if (_closed) return;
    final SocketChannel channel;
    try {
      final extra = _headersForConnect == null
          ? const <String, String>{}
          : await _headersForConnect();
      final headers = {..._headers, ...extra};
      if (!_warnedClearText) _warnClearText(headers);
      channel = await _connector(
        url,
        protocols: _protocols,
        headers: headers,
        pingInterval: _pingInterval,
        connectTimeout: _connectTimeout,
      );
    } catch (error) {
      if (_closed) return;
      _lost(
        error is NetError
            ? error
            : NetOffline('GET', url, '$error', cause: error),
      );
      return;
    }
    if (_closed) {
      unawaited(channel.close(1000, null).catchError((Object _) {}));
      return;
    }
    _channel = channel;
    _openedAt = _clock.elapsedMicroseconds;
    _lastError = null;
    // The queue goes out before the state turns open, so a message sent
    // from an open listener follows the ones that waited.
    final waiting = [..._queue];
    _queue.clear();
    waiting.forEach(channel.send);
    // Listen before the state turns open: a listener that closes the socket
    // then cancels this subscription, instead of the later listen hitting a
    // channel that close() already drained.
    _subscription = channel.messages.listen(
      _messages.add,
      onError: (Object error) {
        _lastError = error;
      },
      onDone: () {
        if (!identical(_channel, channel)) return;
        _channel = null;
        _subscription = null;
        if (_closed) return;
        final openedAt = _openedAt;
        _openedAt = null;
        // Up long enough: a new run of attempts. A server that accepts and
        // drops at once keeps counting, so the policy can give up.
        if (openedAt != null &&
            _clock.elapsedMicroseconds - openedAt >= _stableAfter) {
          _failures = 0;
        }
        final failure = _lastError;
        _lost(
          channel.closeCode == null && failure != null
              ? NetOffline('GET', url, '$failure', cause: failure)
              : NetSocketClosed(url, channel.closeCode, channel.closeReason),
        );
      },
    );
    _state.set(SocketState.open);
    Lucia.logger.log(LogLevel.debug, 'socket ${url.path} open', tag: _tag);
  }

  /// The connection failed or ended with [error]: wait and try again, or
  /// close for good when the policy says no.
  void _lost(Object error) {
    _lastError = error;
    final attempt = _failures++;
    if (attempt >= _reconnect.times || !_retries(error)) {
      Lucia.logger.log(
        LogLevel.warn,
        'socket ${url.path}: $error; not reconnecting',
        tag: _tag,
      );
      unawaited(close());
      return;
    }
    var wait = _reconnect.delay * (1 << (attempt > 20 ? 20 : attempt));
    if (wait > _maxDelay) wait = _maxDelay;
    if (_jitter > 0) {
      wait *= 1 + _jitter * (2 * _random.nextDouble() - 1);
    }
    Lucia.logger.log(
      LogLevel.debug,
      'socket ${url.path}: $error; reconnecting in ${wait.inMilliseconds} ms',
      tag: _tag,
    );
    _state.set(SocketState.reconnecting);
    // A state listener may have called close(): start no timer then.
    if (_closed) return;
    _retryTimer = Timer(wait, () {
      _retryTimer = null;
      unawaited(_connect());
    });
  }

  /// Logs once when credentials would go out in clear text: a `ws://`
  /// URL to another machine with an authorization or cookie header.
  void _warnClearText(Map<String, String> headers) {
    if (url.scheme != 'ws' || _isLoopback(url.host)) return;
    for (final name in headers.keys) {
      final lower = name.toLowerCase();
      if (lower == 'authorization' ||
          lower == 'proxy-authorization' ||
          lower == 'cookie') {
        _warnedClearText = true;
        Lucia.logger.log(
          LogLevel.warn,
          'socket ${url.host}${url.path}: sending $lower over ws:// '
          '(clear text); use wss://',
          tag: _tag,
        );
        return;
      }
    }
  }

  static bool _isLoopback(String host) =>
      host == 'localhost' ||
      host == '::1' ||
      host.startsWith('127.') ||
      host.endsWith('.localhost');

  bool _retries(Object error) {
    final when = _reconnect.when;
    if (when == null) return true;
    try {
      return when(error);
    } catch (whenError, stackTrace) {
      Lucia.logger.log(
        LogLevel.error,
        'reconnect.when threw for socket ${url.path}',
        tag: _tag,
        error: whenError,
        stackTrace: stackTrace,
      );
      return false;
    }
  }
}
