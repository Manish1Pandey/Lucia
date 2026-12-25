import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:lucia/lucia.dart';
// Kept even while lucia.dart exports these too, so it compiles either way.
// ignore: implementation_imports, unnecessary_import
import 'package:lucia/src/core.dart' show inCancelledRun, onRunCancel;
import 'package:lucia_net/lucia_net.dart' show CancelToken;

import 'codec.dart';
import 'interceptor.dart';
import 'method.dart';
import 'status.dart';
import 'transport.dart';

/// The version sent in `user-agent`.
const String luciaGrpcVersion = '0.8.2';

/// A call in progress (FR-GRPC-03): its response messages, headers and
/// trailers. `GrpcChannel.call` returns one; the four call methods are
/// built on it.
abstract interface class GrpcCall<Res> {
  /// The response messages. Fails with a [GrpcError] when the call fails;
  /// cancelling the subscription cancels the call; pausing it applies
  /// backpressure (FR-GRPC-04).
  Stream<Res> get responses;

  /// The response headers. Completes with an empty map when the call failed
  /// before the server answered.
  Future<Map<String, String>> get headers;

  /// The trailers (`grpc-status`, `grpc-message` and the server's own).
  /// Completes when the call ends; an empty map when it failed before the
  /// server answered.
  Future<Map<String, String>> get trailers;

  /// Cancels the call: `RST_STREAM(CANCEL)`; [responses] fails with
  /// `cancelled`.
  void cancel();
}

/// A connection to one gRPC server (FR-GRPC-03): makes calls on a
/// [GrpcTransport], with deadlines, retries, interceptors, compression and
/// logging. On `dart:io`, use `Http2Channel` from
/// `package:lucia_grpc/io.dart`.
///
/// ```dart
/// final reply = await channel.unary(sayHello, HelloRequest()..name = 'Ada');
/// ```
base class GrpcChannel {
  /// Creates a channel on [transport]. [options] are defaults for every
  /// call; [codecs] are the compression codecs it accepts and may send
  /// with; [tag] is the log tag.
  GrpcChannel(
    this.transport, {
    this.options = const CallOptions(),
    List<GrpcInterceptor> interceptors = const [],
    List<GrpcCodec> codecs = const [],
    this.tag = 'grpc',
    String? userAgent,
  }) : interceptors = List.unmodifiable(interceptors),
       _codecs = {for (final c in codecs) c.name: c},
       _acceptEncoding = codecs.isEmpty
           ? null
           : codecs.map((c) => c.name).join(','),
       _userAgent = userAgent == null
           ? 'lucia-grpc-dart/$luciaGrpcVersion'
           : '${_printableAgent(userAgent)} lucia-grpc-dart/$luciaGrpcVersion';

  // HPACK keeps only a character's low byte: anything outside printable
  // ASCII is sent percent-encoded (as UTF-8). Printable ASCII, `%`
  // included, goes out as before.
  static String _printableAgent(String agent) {
    final out = StringBuffer();
    for (final rune in agent.runes) {
      if (rune >= 0x20 && rune <= 0x7e) {
        out.writeCharCode(rune);
      } else {
        for (final b in utf8.encode(String.fromCharCode(rune))) {
          out
            ..write('%')
            ..write(b.toRadixString(16).toUpperCase().padLeft(2, '0'));
        }
      }
    }
    return out.toString();
  }

  /// What the calls run on.
  final GrpcTransport transport;

  /// Defaults for every call; a call's own options win.
  final CallOptions options;

  /// Hooks around every call, in order.
  final List<GrpcInterceptor> interceptors;

  /// The tag of this channel's log lines.
  final String tag;

  final Map<String, GrpcCodec> _codecs;
  final String? _acceptEncoding;
  final String _userAgent;
  bool _closed = false;
  bool _terminated = false;

  /// First attempts of calls started before [shutdown] that are still in
  /// their interceptors; [shutdown] lets them reach the transport first.
  int _admitting = 0;
  Completer<void>? _admitted;

  /// Calls begun and not yet finished, so [terminate] can cancel the ones
  /// with no transport stream yet (in an interceptor, between retries).
  final Set<_Call<Object?, Object?>> _live = {};

  void _admittedOne() {
    _admitting--;
    final done = _admitted;
    if (_admitting == 0 && done != null && !done.isCompleted) done.complete();
  }

  /// The retry policy used when neither the channel nor the call sets one:
  /// 3 retries from 200 ms, for idempotent calls after `unavailable`.
  static const defaultRetry = RetryPolicy();

  /// The connection state, a Lucia store: read `state.state` in a `Watch`
  /// to show it.
  Readable<ChannelState> get state => transport.state;

  /// Calls [method] with one [request] and returns its one response.
  Future<Res> unary<Req, Res>(
    Method<Req, Res> method,
    Req request, {
    CallOptions? options,
  }) => _single(_start(method, null, request, true, options));

  /// Calls [method] with one [request] and returns its response stream.
  Stream<Res> serverStream<Req, Res>(
    Method<Req, Res> method,
    Req request, {
    CallOptions? options,
  }) => _start(method, null, request, true, options).responses;

  /// Calls [method] with a stream of [requests] and returns its one
  /// response.
  Future<Res> clientStream<Req, Res>(
    Method<Req, Res> method,
    Stream<Req> requests, {
    CallOptions? options,
  }) => _single(_start(method, requests, null, false, options));

  /// Calls [method] with a stream of [requests] and returns its response
  /// stream; both flow at the same time.
  Stream<Res> bidi<Req, Res>(
    Method<Req, Res> method,
    Stream<Req> requests, {
    CallOptions? options,
  }) => _start(method, requests, null, false, options).responses;

  /// Starts any kind of call to [method] and returns it, with access to
  /// headers, trailers and [GrpcCall.cancel].
  GrpcCall<Res> call<Req, Res>(
    Method<Req, Res> method,
    Stream<Req> requests, {
    CallOptions? options,
  }) => _start(method, requests, null, false, options);

  /// Like [call] with one request, so the call can be retried.
  GrpcCall<Res> callSingle<Req, Res>(
    Method<Req, Res> method,
    Req request, {
    CallOptions? options,
  }) => _start(method, null, request, true, options);

  /// Takes no new calls, lets the running ones finish, then closes the
  /// connection.
  Future<void> shutdown() {
    _closed = true;
    if (_admitting == 0) return transport.shutdown();
    // Calls already started but still in an (async) interceptor are let
    // through to the transport before it stops taking calls.
    final admitted = _admitted ??= Completer<void>();
    return admitted.future.then((_) => transport.shutdown());
  }

  /// Cancels every call and closes the connection now.
  Future<void> terminate() {
    _closed = true;
    _terminated = true;
    final done = transport.terminate();
    // Calls the transport does not know yet (in an async interceptor or
    // waiting between retries) are cancelled here; this also releases
    // their admission, so a pending shutdown() completes.
    for (final call in _live.toList()) {
      try {
        call._failLocal(GrpcError(StatusCode.cancelled, 'channel terminated'));
      } on Object catch (e, st) {
        Zone.current.handleUncaughtError(e, st);
      }
    }
    final admitted = _admitted;
    if (admitted != null && !admitted.isCompleted) admitted.complete();
    return done;
  }

  _Call<Req, Res> _start<Req, Res>(
    Method<Req, Res> method,
    Stream<Req>? requests,
    Req? single,
    bool hasSingle,
    CallOptions? callOptions,
  ) {
    final call = _Call<Req, Res>(
      this,
      method,
      requests,
      single,
      hasSingle,
      options.merge(callOptions),
    );
    call._begin();
    return call;
  }

  static Future<Res> _single<Req, Res>(_Call<Req, Res> call) {
    final out = Completer<Res>();
    Res? first;
    var count = 0;
    call.responses.listen(
      (message) {
        count++;
        if (count == 1) {
          first = message;
        } else {
          call._failLocal(
            GrpcError(StatusCode.internal, 'more than one response message'),
          );
        }
      },
      onError: (Object e, StackTrace s) {
        if (!out.isCompleted) out.completeError(e, s);
      },
      onDone: () {
        if (out.isCompleted) return;
        if (count == 1) {
          out.complete(first as Res);
        } else {
          out.completeError(
            GrpcError(StatusCode.internal, 'no response message'),
          );
        }
      },
      cancelOnError: true,
    );
    return out.future;
  }

  void _logDone(String path, GrpcError? error, int attempts, Duration elapsed) {
    for (final interceptor in interceptors) {
      try {
        interceptor.onDone(path, error, elapsed);
      } on Object catch (e, s) {
        Lucia.recordError(e, s, reason: 'GrpcInterceptor.onDone threw');
      }
    }
    final logger = Lucia.logger;
    if (error == null) {
      if (!logger.enabled(LogLevel.debug)) return;
      logger.log(
        LogLevel.debug,
        '$path OK (${attempts > 1 ? '$attempts attempts, ' : ''}'
        '${elapsed.inMilliseconds} ms)',
        tag: tag,
      );
      return;
    }
    // A cancel is routine: nothing is built unless debug logs are on.
    if (error.code == StatusCode.cancelled) {
      if (logger.enabled(LogLevel.debug)) {
        logger.log(LogLevel.debug, '$path cancelled', tag: tag);
      }
      return;
    }
    final context = <String, Object?>{
      'path': path,
      'code': error.codeName,
      'attempts': attempts,
    };
    if (error.isBug) {
      Lucia.recordError(
        error,
        StackTrace.current,
        reason: '$path: ${error.codeName}',
        context: context,
      );
    } else if (logger.enabled(LogLevel.warn)) {
      logger.log(
        LogLevel.warn,
        '$path: ${error.codeName}'
        '${error.message == null ? '' : ' ${error.message}'}',
        tag: tag,
        data: context,
      );
    }
  }
}

const _reserved = {
  'content-type',
  'te',
  'user-agent',
  'grpc-timeout',
  'grpc-encoding',
  'grpc-accept-encoding',
  'host',
  'connection',
  'transfer-encoding',
  'upgrade',
  'keep-alive',
  'proxy-connection',
};

final Random _jitter = Random();

final class _Call<Req, Res> implements GrpcCall<Res> {
  _Call(
    this.channel,
    this.method,
    this.requests,
    this.single,
    this.hasSingle,
    this.options,
  );

  final GrpcChannel channel;
  final Method<Req, Res> method;
  final Stream<Req>? requests;

  /// The unary request; dropped once the call commits, when no retry can
  /// send it again, so a large request is not kept while the answer comes.
  Req? single;
  final bool hasSingle;
  final CallOptions options;

  late final StreamController<Res> _out = StreamController<Res>(
    sync: true,
    onPause: _pause,
    onResume: _resume,
    onCancel: _onListenerCancel,
  );
  final Completer<Map<String, String>> _headers = Completer();
  final Completer<Map<String, String>> _trailers = Completer();

  final Stopwatch _clock = Stopwatch();
  int _attempts = 0;
  bool _startedOnce = false;
  bool _holdsAdmission = false;
  bool _transparentUsed = false;
  bool _interceptorRetryUsed = false;
  bool _committed = false; // response headers or a message arrived
  bool _done = false;
  bool _paused = false;

  GrpcStream? _stream;
  // Both cancelled in _finish / _attemptFailed.
  // ignore: cancel_subscriptions
  StreamSubscription<GrpcMessage>? _incoming;
  // ignore: cancel_subscriptions
  StreamSubscription<Req>? _requestSub;
  Timer? _deadline;
  Timer? _retryTimer;
  void Function()? _removeRunListener;

  /// The call's timeout, measured on [_clock] (DateTime.now() ticks in
  /// whole milliseconds on the web, which would end a short deadline up
  /// to a millisecond early).
  Duration? _timeout;
  int _deadlineGeneration = 0;

  /// Every token that cancels this call: the call options' one and any an
  /// interceptor added.
  final Set<CancelToken> _tokens = {};

  /// The options the interceptors returned for the latest attempt; their
  /// retry policy and idempotent flag decide whether it is retried.
  CallOptions? _attemptOptions;

  // Per attempt.
  Map<String, String>? _attemptHeaders;
  List<GrpcMessage>? _backlog;
  GrpcCodec? _responseCodec;
  String? _responseEncoding;

  @override
  Stream<Res> get responses => _out.stream;

  @override
  Future<Map<String, String>> get headers => _headers.future;

  @override
  Future<Map<String, String>> get trailers => _trailers.future;

  @override
  void cancel() => _failLocal(GrpcError(StatusCode.cancelled, 'cancelled'));

  bool get _replayable => hasSingle;

  // The calls still running on each token. One listener per token, not
  // per call: a listener on a future cannot be removed, so one per call
  // would grow a long-lived token without limit. A call leaves its set
  // when it finishes, so the token keeps no finished call either.
  static final _onToken = Expando<Set<_Call<Object?, Object?>>>();

  static Set<_Call<Object?, Object?>> _callsOn(CancelToken token) {
    final existing = _onToken[token];
    if (existing != null) return existing;
    final calls = <_Call<Object?, Object?>>{};
    _onToken[token] = calls;
    // Static, so the closure holds only the set, not a call or the token.
    unawaited(
      token.whenCancelled.then((_) {
        for (final call in calls.toList()) {
          // Isolated as one listener per call was: a throw is reported
          // and the other calls are still cancelled.
          try {
            call.cancel();
          } on Object catch (e, st) {
            Zone.current.handleUncaughtError(e, st);
          }
        }
        calls.clear();
      }),
    );
    return calls;
  }

  void _begin() {
    _clock.start();
    if (channel._closed) {
      _finish(GrpcError(StatusCode.unavailable, 'channel shut down'));
      return;
    }
    final token = options.cancel;
    if (inCancelledRun || (token?.isCancelled ?? false)) {
      _finish(GrpcError(StatusCode.cancelled, 'cancelled'));
      return;
    }
    _removeRunListener = onRunCancel(cancel);
    channel._live.add(this);
    if (token != null) _watchToken(token);
    final timeout = options.timeout;
    if (timeout != null) _armDeadline(timeout);
    unawaited(_attempt());
  }

  /// Ties this call to [token]: cancelling it cancels the call.
  void _watchToken(CancelToken token) {
    if (!_tokens.add(token)) return;
    _callsOn(token).add(this);
  }

  /// Applies the timeout and cancel token an interceptor returned from
  /// [GrpcInterceptor.onCall] (counted from the start of the call, as
  /// call options are). Returns false if the call ended here.
  bool _applyInterceptorOptions(CallOptions opts) {
    final token = opts.cancel;
    if (token != null && !_tokens.contains(token)) {
      if (token.isCancelled) {
        _finish(GrpcError(StatusCode.cancelled, 'cancelled'));
        return false;
      }
      _watchToken(token);
    }
    final timeout = opts.timeout;
    if (timeout != null && timeout != _timeout) {
      _deadline?.cancel();
      _armDeadline(timeout, afterStart: true);
    }
    return true;
  }

  /// Starts the deadline timer for [timeout], counted from the start of
  /// the call; replaces any earlier one.
  void _armDeadline(Duration timeout, {bool afterStart = false}) {
    _timeout = timeout;
    final generation = ++_deadlineGeneration;
    void fire() {
      if (generation != _deadlineGeneration) return;
      _failLocal(
        GrpcError(
          StatusCode.deadlineExceeded,
          'deadline of ${timeout.inMilliseconds} ms passed',
        ),
      );
    }

    // The OS wakes a timer a millisecond or two after it is due (as in
    // lucia_net's retry wait). The first timer is set [_deadlineEarly]
    // short and the real clock decides: the call fails once [timeout]
    // has passed, never before; the last millisecond waits on
    // zero-length timers. A timer far ahead of the real clock means
    // time is simulated (fake_async): the rest is waited out on its
    // timers, so the total is exact there.
    final exact = timeout <= _deadlineEarly * 2;
    final first = exact ? timeout : timeout - _deadlineEarly;
    void check() {
      if (_done || generation != _deadlineGeneration) return;
      final elapsed = _clock.elapsedMicroseconds;
      final left = timeout.inMicroseconds - elapsed;
      if (left <= 0) {
        fire();
      } else if (elapsed < first.inMicroseconds ~/ 2) {
        _deadline = Timer(timeout - first, fire);
      } else {
        // Sleep to 1 ms short again, then zero-length timers: no OS
        // sleep to wake late from at the end.
        _deadline = Timer(
          left < 1500 ? Duration.zero : Duration(microseconds: left - 1000),
          check,
        );
      }
    }

    // Short deadlines: one timer, then the real clock. A browser may run
    // a short timer before it is due on its own clock (seen: 1 ms firing
    // at 0.4 ms in Chrome), so the rest is waited out. A real clock far
    // behind the timer (under a quarter of it) means simulated time: the
    // timer alone decides, so the total stays exact there.
    void fireWhenDue() {
      if (_done || generation != _deadlineGeneration) return;
      final elapsed = _clock.elapsedMicroseconds;
      final left = timeout.inMicroseconds - elapsed;
      if (left > 0 && elapsed * 4 >= timeout.inMicroseconds) {
        _deadline = Timer(Duration(microseconds: left), fireWhenDue);
      } else {
        fire();
      }
    }

    // Armed at the start: the first timer as is. Armed after the start
    // (an interceptor's timeout): shortened by the time already gone,
    // rounded up to whole milliseconds, since the VM truncates a timer to
    // whole milliseconds (980 us would become 0 ms, and [fireWhenDue]
    // would then take the real clock for simulated time and fire early).
    var wait = first;
    if (afterStart) {
      final left = (first - _clock.elapsed).inMicroseconds;
      wait = left <= 0
          ? Duration.zero
          : Duration(milliseconds: (left + 999) ~/ 1000);
    }
    _deadline = Timer(wait, exact ? fireWhenDue : check);
  }

  Future<void> _attempt() async {
    if (_done) return;
    if (_startedOnce) return _attemptOnce(false);
    _startedOnce = true;
    _holdsAdmission = true;
    channel._admitting++;
    try {
      await _attemptOnce(true);
    } finally {
      _releaseAdmission();
    }
  }

  /// Lets [GrpcChannel.shutdown] go on once this first attempt reached the
  /// transport or the call ended (cancelled, deadline) while an interceptor
  /// that never completes still holds it.
  void _releaseAdmission() {
    if (!_holdsAdmission) return;
    _holdsAdmission = false;
    channel._admittedOne();
  }

  Future<void> _attemptOnce(bool first) async {
    _attempts++;
    var opts = options;
    try {
      for (final interceptor in channel.interceptors) {
        final next = interceptor.onCall(method.path, opts);
        opts = next is CallOptions ? next : await next;
        if (_done) return;
      }
    } on GrpcError catch (e) {
      _finish(e);
      return;
    } on Object catch (e) {
      _finish(
        GrpcError.full(StatusCode.internal, 'interceptor failed: $e', cause: e),
      );
      return;
    }
    _attemptOptions = opts;
    if (!_applyInterceptorOptions(opts)) return;
    final metadata = <String, String>{};
    for (final entry in opts.metadata.entries) {
      final rawKey = entry.key;
      for (var i = 0; i < rawKey.length; i++) {
        final c = rawKey.codeUnitAt(i);
        if (c < 0x21 || c > 0x7e) {
          // RFC 9113 8.2.1: no space, control or non-ASCII character in a
          // field name; HPACK would keep only the low byte and send the
          // value under another name.
          _finish(
            GrpcError(
              StatusCode.internal,
              'metadata key ${jsonEncode(rawKey)} is not printable ASCII',
            ),
          );
          return;
        }
      }
      final key = rawKey.toLowerCase();
      if (key.isEmpty || key.startsWith(':') || _reserved.contains(key)) {
        continue;
      }
      final value = entry.value;
      for (var i = 0; i < value.length; i++) {
        final c = value.codeUnitAt(i);
        if (c < 0x20 || c > 0x7e) {
          // HPACK would keep only the low byte, and CR/LF/NUL make a
          // malformed field (RFC 9113 8.2.1).
          _finish(
            GrpcError(
              StatusCode.internal,
              'metadata $key: value is not printable ASCII',
            ),
          );
          return;
        }
      }
      metadata[key] = value;
    }
    final timeout = _timeout;
    if (timeout != null) {
      final left = timeout - _clock.elapsed;
      if (left <= Duration.zero) {
        _finish(GrpcError(StatusCode.deadlineExceeded, 'deadline passed'));
        return;
      }
      metadata['grpc-timeout'] = encodeTimeout(left);
    }
    GrpcCodec? requestCodec;
    final compression = opts.compression;
    if (compression != null && compression != 'identity') {
      requestCodec = channel._codecs[compression];
      if (requestCodec == null) {
        _finish(GrpcError(StatusCode.internal, 'no codec named $compression'));
        return;
      }
      metadata['grpc-encoding'] = compression;
    }
    final accept = channel._acceptEncoding;
    if (accept != null) metadata['grpc-accept-encoding'] = accept;
    metadata['user-agent'] = channel._userAgent;

    if (channel._closed && (!first || channel._terminated)) {
      // A retry ran after shutdown(), or the channel was terminated: fail
      // the way a new call would, not with the transport's send error. A
      // first attempt of a call started before shutdown() (still in a slow
      // interceptor then) goes on: shutdown() lets running calls finish.
      _finish(GrpcError(StatusCode.unavailable, 'channel shut down'));
      return;
    }
    _attemptHeaders = null;
    _backlog = null;
    _responseCodec = null;
    _responseEncoding = null;
    final GrpcStream stream;
    try {
      stream = channel.transport.start(
        method.path,
        metadata,
        waitForReady: opts.waitForReady ?? false,
      );
    } on GrpcError catch (e) {
      unawaited(_attemptFailed(e, const {}));
      return;
    } on Object catch (e) {
      // A custom transport's own failure still ends the call.
      unawaited(
        _attemptFailed(
          GrpcError.full(StatusCode.internal, '$e', cause: e),
          const {},
        ),
      );
      return;
    }
    _stream = stream;
    final maxReceive = opts.maxReceiveMessageBytes ?? _defaultMaxReceive;
    if (stream is GrpcMessageLimit) {
      (stream as GrpcMessageLimit).maxMessageBytes = maxReceive;
    }
    unawaited(
      stream.headers.then((h) {
        if (!identical(_stream, stream)) return;
        _attemptHeaders = h;
        final bad = _httpError(h);
        if (bad != null && h['grpc-status'] == null) {
          _backlog = null;
          unawaited(_attemptFailed(bad, h, headers: h));
          return;
        }
        // Response headers commit the call (gRPC A6): the app sees them at
        // once, also on a stream that sends nothing yet. A Trailers-Only
        // answer is the status, not headers: it stays uncommitted, so its
        // error can still be retried.
        if (h['grpc-status'] == null && !_done) {
          _committed = true;
          single = null;
          if (!_headers.isCompleted) _headers.complete(h);
        }
        final backlog = _backlog;
        _backlog = null;
        if (backlog != null) {
          for (final m in backlog) {
            _onMessage(stream, m, maxReceive);
          }
        }
      }, onError: (Object _) {}),
    );
    // ignore: cancel_subscriptions
    final incoming = stream.incoming.listen(
      (m) {
        if (_attemptHeaders == null) {
          (_backlog ??= []).add(m);
        } else {
          _onMessage(stream, m, maxReceive);
        }
      },
      onError: (Object e, StackTrace s) {
        if (!identical(_stream, stream)) return;
        final error = e is GrpcError
            ? e
            : GrpcError.full(StatusCode.unavailable, '$e', cause: e);
        unawaited(_attemptFailed(error, const {}));
      },
      onDone: () => unawaited(_onIncomingDone(stream, maxReceive)),
    );
    _incoming = incoming;
    if (_paused) incoming.pause();
    _sendRequests(stream, requestCodec, opts);
  }

  static const _defaultMaxReceive = 4 * 1024 * 1024;

  /// How much earlier than due the first deadline timer is set.
  static const _deadlineEarly = Duration(microseconds: 2500);

  void _sendRequests(GrpcStream stream, GrpcCodec? codec, CallOptions opts) {
    final maxSend = opts.maxSendMessageBytes;
    GrpcMessage? encode(Req request) {
      List<int> bytes;
      try {
        bytes = method.encodeRequest(request);
        if (codec != null) bytes = codec.encode(bytes);
      } on Object catch (e) {
        _failLocal(
          GrpcError.full(
            StatusCode.internal,
            'could not encode the request: $e',
            cause: e,
          ),
        );
        return null;
      }
      if (maxSend != null && bytes.length > maxSend) {
        _failLocal(
          GrpcError(
            StatusCode.resourceExhausted,
            'request message of ${bytes.length} bytes, limit $maxSend',
          ),
        );
        return null;
      }
      return GrpcMessage(
        bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
        compressed: codec != null,
      );
    }

    if (hasSingle) {
      final message = encode(single as Req);
      if (message == null) return;
      final Future<void> sent;
      try {
        sent = stream.send(message);
      } on Object catch (e) {
        _failSend(e);
        return;
      }
      sent.then(
        (_) {
          if (identical(_stream, stream) && !_done) _closeSend(stream);
        },
        onError: (Object _) {
          // The stream reports its own failure on incoming.
        },
      );
      return;
    }
    final source = requests!;
    _requestSub = source.listen(
      (request) {
        final message = encode(request);
        if (message == null || _done) return;
        // ignore: cancel_subscriptions
        final sub = _requestSub!..pause();
        final Future<void> sent;
        try {
          sent = stream.send(message);
        } on Object catch (e) {
          _failSend(e);
          return;
        }
        sent.then((_) {
          if (!_done) sub.resume();
        }, onError: (Object _) {});
      },
      onError: (Object e, StackTrace s) {
        _failLocal(
          GrpcError.full(
            StatusCode.cancelled,
            'the request stream failed: $e',
            cause: e,
          ),
        );
      },
      onDone: () {
        _requestSub = null;
        if (!_done && identical(_stream, stream)) _closeSend(stream);
      },
      cancelOnError: true,
    );
  }

  /// Calls `closeSend`, ending the call if the transport throws.
  void _closeSend(GrpcStream stream) {
    try {
      stream.closeSend();
    } on Object catch (e) {
      _failSend(e);
    }
  }

  /// Ends the call when a transport's `send` throws instead of failing
  /// its future.
  void _failSend(Object e) {
    _failLocal(
      e is GrpcError
          ? e
          : GrpcError.full(
              StatusCode.internal,
              'could not send the request: $e',
              cause: e,
            ),
    );
  }

  void _onMessage(GrpcStream stream, GrpcMessage raw, int maxReceive) {
    if (_done || !identical(_stream, stream)) return;
    var data = raw.data;
    if (data.length > maxReceive) {
      _failLocal(
        GrpcError(
          StatusCode.resourceExhausted,
          'response message of ${data.length} bytes, limit $maxReceive',
        ),
      );
      return;
    }
    if (raw.compressed) {
      var codec = _responseCodec;
      if (codec == null) {
        final encoding = _responseEncoding ??=
            _attemptHeaders?['grpc-encoding'] ?? '';
        if (encoding.isEmpty || encoding == 'identity') {
          _failLocal(
            GrpcError(
              StatusCode.internal,
              'compressed message without grpc-encoding',
            ),
          );
          return;
        }
        codec = _responseCodec = channel._codecs[encoding];
        if (codec == null) {
          _failLocal(
            GrpcError(
              StatusCode.unimplemented,
              'response compressed with unsupported $encoding',
            ),
          );
          return;
        }
      }
      try {
        final List<int>? inflated = codec is GrpcBoundedCodec
            ? codec.decodeAtMost(data, maxReceive)
            : codec.decode(data);
        if (inflated == null) {
          _failLocal(
            GrpcError(
              StatusCode.resourceExhausted,
              'response message inflates past $maxReceive bytes',
            ),
          );
          return;
        }
        data = inflated is Uint8List ? inflated : Uint8List.fromList(inflated);
      } on Object catch (e) {
        _failLocal(
          GrpcError.full(
            StatusCode.internal,
            'could not decompress: $e',
            cause: e,
          ),
        );
        return;
      }
      if (data.length > maxReceive) {
        _failLocal(
          GrpcError(
            StatusCode.resourceExhausted,
            'response message of ${data.length} bytes, limit $maxReceive',
          ),
        );
        return;
      }
    }
    final Res message;
    try {
      message = method.decode(data);
    } on Object catch (e) {
      _failLocal(
        GrpcError.full(
          StatusCode.internal,
          'could not decode the response: $e',
          cause: e,
        ),
      );
      return;
    }
    if (!_committed) {
      _committed = true;
      single = null;
      final h = _attemptHeaders;
      if (h != null && !_headers.isCompleted) _headers.complete(h);
    }
    _out.add(message);
  }

  Future<void> _onIncomingDone(GrpcStream stream, int maxReceive) async {
    if (_done || !identical(_stream, stream)) return;
    Map<String, String> headers;
    Map<String, String> trailers;
    try {
      headers = await stream.headers;
      trailers = await stream.trailers;
    } on GrpcError catch (e) {
      if (identical(_stream, stream)) await _attemptFailed(e, const {});
      return;
    } on Object catch (e) {
      if (identical(_stream, stream)) {
        await _attemptFailed(
          GrpcError.full(StatusCode.unavailable, '$e', cause: e),
          const {},
        );
      }
      return;
    }
    if (_done || !identical(_stream, stream)) return;
    // Messages that waited for the headers.
    _attemptHeaders ??= headers;
    final backlog = _backlog;
    _backlog = null;
    if (backlog != null) {
      for (final m in backlog) {
        _onMessage(stream, m, maxReceive);
      }
    }
    if (_done) return;
    final error = _statusOf(headers, trailers);
    if (error == null) {
      _finish(null, headers: headers, trailers: trailers);
    } else {
      await _attemptFailed(error, trailers, headers: headers);
    }
  }

  /// An error for response headers that are not a gRPC answer: a
  /// non-200 `:status` (gRPC's HTTP mapping) or a content type other than
  /// `application/grpc*` (`unknown`). Null when they are fine or absent.
  static GrpcError? _httpError(Map<String, String> headers) {
    final statusText = headers[':status'];
    if (statusText != null && statusText != '200') {
      final http = int.tryParse(statusText) ?? 0;
      return GrpcError.full(
        StatusCode.fromHttpStatus(http),
        'HTTP $http',
        trailers: headers,
      );
    }
    final type = headers['content-type'];
    if (type != null && !type.startsWith('application/grpc')) {
      return GrpcError.full(
        StatusCode.unknown,
        'not a gRPC response (content type "$type")',
        trailers: headers,
      );
    }
    return null;
  }

  static GrpcError? _statusOf(
    Map<String, String> headers,
    Map<String, String> trailers,
  ) {
    final httpError = _httpError(headers);
    if (httpError != null) return httpError;
    final statusText = trailers['grpc-status'] ?? headers['grpc-status'];
    final parsed = statusText == null ? null : int.tryParse(statusText.trim());
    if (parsed == null) {
      if (headers[':status'] == null &&
          headers['content-type'] == null &&
          trailers.isEmpty) {
        return GrpcError(StatusCode.unknown, 'the response had no headers');
      }
      return GrpcError.full(
        StatusCode.unknown,
        statusText == null
            ? 'no grpc-status in the trailers'
            : 'bad grpc-status "$statusText"',
        trailers: trailers,
      );
    }
    final status = parsed >= 0 && parsed <= 16 ? parsed : StatusCode.unknown;
    if (status == StatusCode.ok) return null;
    final message = trailers['grpc-message'] ?? headers['grpc-message'];
    final details =
        trailers['grpc-status-details-bin'] ??
        headers['grpc-status-details-bin'];
    Uint8List? detailBytes;
    if (details != null) {
      try {
        detailBytes = decodeBinaryHeader(details);
      } on FormatException {
        detailBytes = null;
      }
    }
    final text = message == null ? null : decodeGrpcMessage(message);
    return GrpcError.full(
      status,
      status == parsed
          ? text
          : 'grpc-status $parsed${text == null ? '' : ': $text'}',
      details: detailBytes,
      trailers: trailers,
    );
  }

  Future<void> _attemptFailed(
    GrpcError error,
    Map<String, String> trailers, {
    Map<String, String>? headers,
  }) async {
    if (_done) return;
    final stream = _stream;
    unawaited(_incoming?.cancel());
    _incoming = null;
    _stream = null;
    stream?.cancel();
    // A call the server never saw is sent again at once (FR-GRPC-09).
    if (error.unprocessed && _replayable && !_committed && !_transparentUsed) {
      _transparentUsed = true;
      _attempts--;
      unawaited(_attempt());
      return;
    }
    final delay = _retryDelay(error, trailers);
    if (delay != null) {
      _retryTimer = Timer(delay, () {
        _retryTimer = null;
        unawaited(_attempt());
      });
      return;
    }
    if (_replayable && !_committed && !_interceptorRetryUsed) {
      for (final interceptor in channel.interceptors) {
        bool again;
        try {
          final answer = interceptor.onError(method.path, error, _attempts);
          again = answer is bool ? answer : await answer;
        } on Object catch (e, s) {
          Lucia.recordError(e, s, reason: 'GrpcInterceptor.onError threw');
          again = false;
        }
        if (_done) return;
        if (again) {
          _interceptorRetryUsed = true;
          unawaited(_attempt());
          return;
        }
      }
    }
    _finish(error, headers: headers, trailers: trailers);
  }

  Duration? _retryDelay(GrpcError error, Map<String, String> trailers) {
    if (!_replayable || _committed) return null;
    final opts = _attemptOptions ?? options;
    final policy = opts.retry ?? GrpcChannel.defaultRetry;
    if (_attempts > policy.times) return null;
    final when = policy.when;
    bool retry;
    if (when != null) {
      try {
        retry = when(error);
      } on Object catch (e, s) {
        Lucia.recordError(e, s, reason: 'RetryPolicy.when threw');
        retry = false;
      }
    } else {
      final idempotent = opts.idempotent ?? method.idempotent;
      retry = idempotent && error.code == StatusCode.unavailable;
    }
    if (!retry) return null;
    Duration delay;
    final pushback = trailers['grpc-retry-pushback-ms'];
    if (pushback != null) {
      final ms = int.tryParse(pushback.trim());
      if (ms == null || ms < 0) return null;
      delay = Duration(milliseconds: ms);
    } else {
      final base = policy.delay.inMicroseconds * pow(2, _attempts - 1);
      final jittered = base * (0.8 + _jitter.nextDouble() * 0.4);
      delay = Duration(microseconds: jittered.round());
    }
    final timeout = _timeout;
    if (timeout != null && _clock.elapsed + delay > timeout) return null;
    return delay;
  }

  void _failLocal(GrpcError error) {
    if (_done) return;
    _stream?.cancel();
    _finish(error);
  }

  void _finish(
    GrpcError? error, {
    Map<String, String>? headers,
    Map<String, String>? trailers,
  }) {
    if (_done) return;
    _done = true;
    channel._live.remove(this);
    _releaseAdmission();
    _deadline?.cancel();
    _retryTimer?.cancel();
    _removeRunListener?.call();
    _removeRunListener = null;
    for (final token in _tokens) {
      _onToken[token]?.remove(this);
    }
    final requestSub = _requestSub;
    _requestSub = null;
    if (requestSub != null) unawaited(requestSub.cancel());
    final incoming = _incoming;
    _incoming = null;
    if (incoming != null && error != null) unawaited(incoming.cancel());
    // A stream still open on this side (a bidi call the server ended
    // before the requests did) is reset, so it frees its slot.
    final stream = _stream;
    _stream = null;
    stream?.cancel();
    if (!_headers.isCompleted) {
      _headers.complete(headers ?? _attemptHeaders ?? const {});
    }
    if (!_trailers.isCompleted) _trailers.complete(trailers ?? const {});
    if (error != null) {
      // A microtask later: cancel() and the deadline may run inside the
      // app's own code, before it listens to what it got back
      // (`final f = call.responses.toList(); call.cancel(); await f;`).
      scheduleMicrotask(() {
        if (_out.isClosed) return;
        _out.addError(error);
        unawaited(_out.close());
      });
    } else if (!_out.isClosed) {
      unawaited(_out.close());
    }
    channel._logDone(method.path, error, _attempts, _clock.elapsed);
  }

  void _pause() {
    _paused = true;
    _incoming?.pause();
  }

  void _resume() {
    _paused = false;
    _incoming?.resume();
  }

  void _onListenerCancel() {
    // The app stopped listening: the call is abandoned.
    if (_done) return;
    _stream?.cancel();
    _finish(GrpcError(StatusCode.cancelled, 'cancelled'));
  }
}
