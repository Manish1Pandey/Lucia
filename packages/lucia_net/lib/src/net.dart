import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:lucia/lucia.dart';

import 'body.dart';
import 'cache.dart';
import 'errors.dart';
import 'http_transport.dart';
import 'json_decode_io.dart'
    if (dart.library.js_interop) 'json_decode_web.dart';
import 'json_fast.dart' show JsonElementReader;
import 'socket.dart';
import 'transport.dart';

/// Progress of an upload or download: bytes done, and the total when known.
typedef Progress = void Function(int done, int? total);

/// Cancels the requests it is given to (FR-51).
///
/// ```dart
/// final cancel = CancelToken();
/// net.get('/report', cancel: cancel);
/// cancel.cancel();
/// ```
final class CancelToken {
  /// Creates a token that is not cancelled yet.
  CancelToken();

  // Synchronous: a cancel reaches the requests (and their sockets) at once,
  // not a microtask later.
  final Completer<void> _done = Completer<void>.sync();

  /// Whether [cancel] was called.
  bool get isCancelled => _done.isCompleted;

  /// Completes on [cancel].
  Future<void> get whenCancelled => _done.future;

  /// Cancels every request using this token; they fail with
  /// `NetCancelled`.
  void cancel() {
    if (_done.isCompleted) return;
    _done.complete();
    final listeners = List.of(_listeners);
    _listeners.clear();
    // Each listener is guarded: an error is reported in its own zone and
    // the other listeners still run.
    for (final listener in listeners) {
      listener();
    }
  }

  // Calls running with this token: each one removes itself when it ends,
  // so a long-lived token does not keep finished calls (and their bodies)
  // alive, as a listener on [whenCancelled] (never removed) would.
  final Set<void Function()> _listeners = <void Function()>{};

  /// Runs [onCancel] (in the current zone, its errors reported there, as
  /// a listener on [whenCancelled] would) on [cancel]; the returned
  /// function removes it.
  void Function() _listen(void Function() onCancel) {
    final listener = Zone.current.bindCallbackGuarded(onCancel);
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}

/// A file in a multipart upload (FR-51). On mobile and desktop,
/// `fileFromPath` in `package:lucia_net/io.dart` reads one from disk.
final class FormFile {
  /// A file from bytes in memory.
  FormFile(
    this.field,
    List<int> bytes, {
    required this.filename,
    this.contentType = 'application/octet-stream',
  }) : _open = (() => Stream.value(bytes)),
       length = bytes.length;

  /// A file from a stream of [length] bytes, read while sending.
  ///
  /// A stream can be listened to once, so a request with this file cannot
  /// be sent again (a retry or an `AuthInterceptor` re-send fails). Use
  /// [FormFile.open] when the file must survive a re-send.
  FormFile.stream(
    this.field,
    Stream<List<int>> stream,
    this.length, {
    required this.filename,
    this.contentType = 'application/octet-stream',
  }) : _open = (() => stream);

  /// A file of [length] bytes whose content [open] returns as a new stream
  /// each time the request is sent, so retries and re-sends work.
  FormFile.open(
    this.field,
    Stream<List<int>> Function() open,
    this.length, {
    required this.filename,
    this.contentType = 'application/octet-stream',
  }) : _open = open;

  /// The form field name.
  final String field;

  /// The file name sent to the server.
  final String filename;

  /// The MIME type.
  final String contentType;

  /// The size in bytes.
  final int length;

  final Stream<List<int>> Function() _open;
}

/// A request (FR-51). `Net`'s methods build one; interceptors may change it
/// with [copyWith].
final class NetRequest {
  /// Creates a request. Give at most one body: [json], [form], [bytes] or
  /// [files] (with [form] as the other fields).
  NetRequest(
    this.method,
    this.path, {
    this.query = const {},
    Map<String, String> headers = const {},
    this.json,
    this.form,
    this.bytes,
    this.files,
    this.timeout,
    this.cancel,
    this.onSend,
    this.onReceive,
    this.maxAge,
    this.maxResponseBytes,
    this.extra = const {},
    this.shareInFlight,
  }) : headers = {
         for (final e in headers.entries) e.key.toLowerCase(): e.value,
       } {
    final bodies =
        (json != null ? 1 : 0) +
        (bytes != null ? 1 : 0) +
        (files != null || form != null ? 1 : 0);
    if (bodies > 1) {
      throw ArgumentError('Give one body: json, form, bytes or files.');
    }
  }

  /// GET, POST, ...
  final String method;

  /// A path joined to the base URL, or a full `http(s)://` URL.
  final String path;

  /// Query parameters; nulls are left out, lists repeat the name.
  final Map<String, Object?> query;

  /// Headers, lower-case names.
  final Map<String, String> headers;

  /// A JSON body.
  final Object? json;

  /// A form body (`application/x-www-form-urlencoded`), or the text fields
  /// of a multipart upload.
  final Map<String, String>? form;

  /// A raw body.
  final List<int>? bytes;

  /// Files: makes the body `multipart/form-data`.
  final List<FormFile>? files;

  /// Overrides `Net.timeout` for this call.
  final Duration? timeout;

  /// Cancels this call.
  final CancelToken? cancel;

  /// Upload progress.
  final Progress? onSend;

  /// Download progress.
  final Progress? onReceive;

  /// For GET with a cache: a cached answer younger than this is used
  /// without asking the server.
  final Duration? maxAge;

  /// Overrides `Net.maxResponseBytes` for this call: the largest body, in
  /// bytes, it may read. Null uses the client's limit. On [Net.stream] the
  /// client's limit does not apply (streams are for big downloads); this
  /// one does, when given.
  final int? maxResponseBytes;

  /// Your own values, for interceptors.
  final Map<String, Object?> extra;

  /// Overrides `Net.shareInFlight` for this call: whether this GET or HEAD
  /// may share one network call with identical calls in flight. Null uses
  /// the client's setting.
  final bool? shareInFlight;

  /// Shared by a request and its copies: what interceptors noted when it
  /// was sent (the token `AuthInterceptor` put in, for one).
  _Sent? _sent;

  /// Whether this is the request an interceptor's `onError` returned, sent
  /// again. Its failure still reaches every `onError`, but nothing is sent
  /// a third time: skip side effects such as a token refresh then.
  bool get resent => _resent;
  bool _resent = false;

  /// A copy with [headers] taken as they are: the names are lower case
  /// already and the body was checked when this request was made.
  NetRequest._copy(NetRequest from, this.headers)
    : method = from.method,
      path = from.path,
      query = from.query,
      json = from.json,
      form = from.form,
      bytes = from.bytes,
      files = from.files,
      timeout = from.timeout,
      cancel = from.cancel,
      onSend = from.onSend,
      onReceive = from.onReceive,
      maxAge = from.maxAge,
      maxResponseBytes = from.maxResponseBytes,
      extra = from.extra,
      shareInFlight = from.shareInFlight,
      _sent = (from._sent ??= _Sent()),
      _resent = from._resent;

  /// A copy with the given fields replaced.
  NetRequest copyWith({
    String? path,
    Map<String, Object?>? query,
    Map<String, String>? headers,
    Map<String, Object?>? extra,
  }) =>
      NetRequest(
          method,
          path ?? this.path,
          query: query ?? this.query,
          headers: headers ?? this.headers,
          json: json,
          form: form,
          bytes: bytes,
          files: files,
          timeout: timeout,
          cancel: cancel,
          onSend: onSend,
          onReceive: onReceive,
          maxAge: maxAge,
          maxResponseBytes: maxResponseBytes,
          extra: extra ?? this.extra,
          shareInFlight: shareInFlight,
        )
        .._sent = (_sent ??= _Sent())
        .._resent = _resent;

  /// A copy with the header [name] (lower case) set to [value].
  NetRequest _withHeader(String name, String value) =>
      NetRequest._copy(this, {...headers, name: value});
}

/// The timeouts of a [Net]'s calls in flight, on one timer set for the
/// soonest. A call that ends leaves the timer alone while other calls are
/// in flight, and a new call with a later deadline does not touch it. Once
/// no call is in flight the timer is stopped within the same microtask run
/// (a call started back to back reuses it), and at once by `Net.close`.
final class _Timeouts {
  static final Stopwatch _clock = Stopwatch()..start();

  /// Microseconds on a monotonic clock.
  static int get now => _clock.elapsedMicroseconds;

  final Set<_Call> _active = {};
  Timer? _timer;
  int _fireAt = 0;

  /// The zone [_timer] was created in; the idle check runs there, so a
  /// fake-async test flushes it with its other microtasks.
  Zone _zone = Zone.root;

  /// Microtask hops left before an idle timer is stopped, and whether that
  /// check is queued.
  int _idleHops = 0;
  bool _idleCheckQueued = false;

  /// How many microtask hops a timer outlives the last call. Setting or
  /// stopping the soonest timer costs a message to the VM's event handler
  /// (several microseconds each), so calls made back to back (the next one
  /// starts in the same microtask run the last one ended in) share one
  /// timer instead of setting and stopping one each. No timer outlives
  /// the microtask queue: a flush (`FakeAsync.flushMicrotasks`, the end of
  /// the event loop turn) stops it.
  static const _idleHopLimit = 32;

  void add(_Call call) {
    final deadline = now + call.limit.inMicroseconds;
    call._deadline = deadline;
    _active.add(call);
    if (_timer == null || deadline < _fireAt) _schedule(deadline);
  }

  void remove(_Call call) {
    // With nothing in flight no timer may stay set: a pending timer keeps
    // the program alive and fails Flutter widget tests that end here. It is
    // stopped a few microtask hops later, so a call that follows at once
    // reuses it (see [_idleHopLimit]).
    if (_active.remove(call) && _active.isEmpty && _timer != null) {
      _idleHops = _idleHopLimit;
      if (!_idleCheckQueued) {
        _idleCheckQueued = true;
        _zone.scheduleMicrotask(_idleCheck);
      }
    }
  }

  void _idleCheck() {
    if (_active.isNotEmpty || _timer == null) {
      // In use again (its next idle moment queues a new check), or stopped.
      _idleCheckQueued = false;
      return;
    }
    if (--_idleHops > 0) {
      _zone.scheduleMicrotask(_idleCheck);
      return;
    }
    _idleCheckQueued = false;
    _timer!.cancel();
    _timer = null;
    _zone = Zone.root;
  }

  /// Stops the timer and cancels the calls in flight (`Net.close`).
  void close() {
    _timer?.cancel();
    _timer = null;
    final calls = _active.toList();
    _active.clear();
    for (final call in calls) {
      call._cancel();
    }
  }

  void _schedule(int at) {
    _timer?.cancel();
    _fireAt = at;
    final wait = at - now;
    _zone = Zone.current;
    _timer = Timer(Duration(microseconds: wait < 0 ? 0 : wait), _fire);
  }

  void _fire() {
    _timer = null;
    final time = now;
    int? next;
    for (final call in _active.toList()) {
      if (call._deadline <= time) {
        _active.remove(call);
        call._timedOut();
      } else if (next == null || call._deadline < next) {
        next = call._deadline;
      }
    }
    if (next != null) _schedule(next);
  }
}

/// What was sent, shared by a [NetRequest] and its copies.
final class _Sent {
  // One interceptor is the usual case; more go to [_more].
  Object? _key;
  String? _value;
  Map<Object, String>? _more;

  String? operator [](Object key) =>
      identical(key, _key) ? _value : _more?[key];

  void operator []=(Object key, String value) {
    if (_key == null || identical(key, _key)) {
      _key = key;
      _value = value;
    } else {
      (_more ??= {})[key] = value;
    }
  }
}

/// A response (FR-51).
final class NetResponse {
  /// Creates a response.
  NetResponse({
    required this.request,
    required this.url,
    required this.status,
    required this.headers,
    required this.bytes,
    this.fromCache = false,
    this.stale = false,
    this.elapsed = Duration.zero,
  });

  /// The request that got this answer.
  final NetRequest request;

  /// The full URL called.
  final Uri url;

  /// The status code.
  final int status;

  /// The headers, lower-case names.
  final Map<String, String> headers;

  /// The body bytes.
  final List<int> bytes;

  /// Whether it came from the cache.
  final bool fromCache;

  /// Whether it is an old cached answer used because the server could not
  /// be reached.
  final bool stale;

  /// How long the call took.
  final Duration elapsed;

  /// The body as text (UTF-8 unless the content type names another
  /// charset that Dart knows).
  String get text => _encoding.decode(bytes);

  /// The body as JSON, or null when empty. UTF-8 bodies are decoded
  /// straight from the bytes.
  Object? get json {
    if (bytes.isEmpty) return null;
    final encoding = _encoding;
    if (!identical(encoding, utf8)) return jsonDecode(encoding.decode(bytes));
    final body = bytes;
    return body is Uint8List ? decodeUtf8Json(body) : _utf8Json.convert(body);
  }

  static final _charset = RegExp(
    r'charset\s*=\s*"?([\w-]+)',
    caseSensitive: false,
  );
  static final _utf8Json = utf8.decoder.fuse(const JsonDecoder());

  // The last content type with a charset and its encoding: a server
  // answers with the same one every time, so the pattern runs once.
  static String? _lastType;
  static Encoding _lastEncoding = utf8;

  Encoding get _encoding => _encodingOf(headers['content-type']);

  /// The charset a `content-type` names, when Dart knows it; else UTF-8.
  static Encoding _encodingOf(String? type) {
    if (type == null || !type.toLowerCase().contains('charset')) return utf8;
    if (type == _lastType) return _lastEncoding;
    final match = _charset.firstMatch(type);
    final named = match == null ? null : Encoding.getByName(match.group(1));
    final encoding = named == null || named.name == 'utf-8' ? utf8 : named;
    _lastType = type;
    _lastEncoding = encoding;
    return encoding;
  }
}

/// Hooks into every request (FR-51): add headers, refresh tokens, measure.
abstract class Interceptor {
  /// Const constructor for subclasses.
  const Interceptor();

  /// Before sending: return the request to send (changed or not).
  FutureOr<NetRequest> onRequest(NetRequest request) => request;

  /// After a successful answer: return the response to use.
  FutureOr<NetResponse> onResponse(NetResponse response) => response;

  /// After a failure: return a request to send once more (for example
  /// after refreshing a token), or null to fail with [error].
  ///
  /// Interceptors are asked in order until one returns a request. A call is
  /// sent again this way at most once: if the re-sent request fails too,
  /// every interceptor's [onError] still hears of it (for logs and
  /// metrics) with [NetRequest.resent] true, but what they return is
  /// ignored and the failure is final (after retries).
  FutureOr<NetRequest?> onError(NetError error, NetRequest request) => null;
}

/// Adds the auth header to every request and, on a 401, calls [refresh]
/// once (shared by requests failing together) and retries (FR-51).
///
/// It remembers the token each request went out with. A 401 for a token
/// that was replaced in the meantime (a refresh finished while the request
/// was on its way) is re-sent with the new token, without another refresh.
///
/// ```dart
/// AuthInterceptor(
///   token: () => session.token,
///   refresh: session.refresh, // stores the new token, true on success
/// )
/// ```
final class AuthInterceptor extends Interceptor {
  /// Creates the interceptor.
  AuthInterceptor({
    required this.token,
    this.refresh,
    this.header = 'authorization',
    this.scheme = 'Bearer',
  });

  /// The current token, or null for none.
  final FutureOr<String?> Function() token;

  /// Gets and stores a new token; returns false when it cannot (the user
  /// must sign in again).
  final Future<bool> Function()? refresh;

  /// The header name.
  final String header;

  /// Put before the token (`Bearer`); empty for the bare token.
  final String scheme;

  Future<bool>? _refreshing;

  late final String _name = header.toLowerCase();

  String _value(String token) => scheme.isEmpty ? token : '$scheme $token';

  @override
  FutureOr<NetRequest> onRequest(NetRequest request) {
    final value = token();
    return value is Future<String?>
        ? value.then((v) => _withToken(request, v))
        : _withToken(request, value);
  }

  NetRequest _withToken(NetRequest request, String? value) {
    if (value == null) return request;
    final sent = _value(value);
    final copy = request._withHeader(_name, sent);
    copy._sent![this] = sent;
    return copy;
  }

  @override
  Future<NetRequest?> onError(NetError error, NetRequest request) async {
    final refresh = this.refresh;
    if (refresh == null ||
        request.resent ||
        error is! NetHttpError ||
        error.status != 401) {
      return null;
    }
    // A refresh is running: wait for it and re-send.
    final running = _refreshing;
    if (running != null) return await running ? request : null;
    // The token changed after this request left: re-send with the new one.
    final sent = request._sent?[this];
    if (sent != null) {
      final now = await token();
      if (now == null) return null;
      if (_value(now) != sent) return request;
    }
    final ok = await (_refreshing ??= refresh().whenComplete(
      () => _refreshing = null,
    ));
    return ok ? request : null;
  }
}

/// A response whose body is read as it arrives (FR-51), for big downloads.
final class NetStream {
  NetStream._(
    this.url,
    this.status,
    this.headers,
    this.contentLength,
    this.body,
  );

  /// The full URL called.
  final Uri url;

  /// The status code.
  final int status;

  /// The headers, lower-case names.
  final Map<String, String> headers;

  /// The body length when known.
  final int? contentLength;

  /// The body; fails with `NetCancelled` / `NetTimeout` if stopped.
  final Stream<List<int>> body;
}

/// The HTTP client (FR-51).
///
/// ```dart
/// final net = Net(baseUrl: 'https://api.shop.dev');
/// final user = await net.get('/me', as: User.fromJson);
/// ```
///
/// Inside a store's `restartable`, `debounced` or other task, a request is
/// cancelled when the task restarts or the store is disposed.
final class Net {
  /// Creates a client. All arguments are optional.
  ///
  /// [allowHttpsToHttpRedirect] lets the default [HttpTransport] follow a
  /// redirect from `https` to plain `http`; off by default, so a call made
  /// over TLS never continues in the clear (such a redirect fails with
  /// `NetOffline`). It has no effect when you pass your own [transport]
  /// (set it on that transport), nor on web, where the browser decides.
  Net({
    this.baseUrl = '',
    Transport? transport,
    Map<String, String> headers = const {},
    this.timeout = const Duration(seconds: 30),
    this.retry = const RetryPolicy(
      times: 2,
      delay: Duration(milliseconds: 300),
    ),
    this.deadline = const Duration(seconds: 60),
    List<Interceptor> interceptors = const [],
    this.cache,
    this.staleWhenOffline = true,
    this.tag = 'net',
    this.maxResponseBytes = defaultMaxResponseBytes,
    bool allowHttpsToHttpRedirect = false,
    this.shareInFlight = false,
  }) : transport =
           transport ??
           HttpTransport(allowHttpsToHttpRedirect: allowHttpsToHttpRedirect),
       headers = {
         'accept': 'application/json',
         for (final e in headers.entries) e.key.toLowerCase(): e.value,
       },
       interceptors = List.unmodifiable(interceptors),
       _decodesWhileReading = interceptors.every((i) => i is AuthInterceptor);

  /// Joined in front of every relative path.
  final String baseUrl;

  /// What sends the requests.
  final Transport transport;

  /// Sent with every request.
  final Map<String, String> headers;

  /// Longest a call may take, body included.
  final Duration timeout;

  /// How many retries, the first wait (doubling after each), and which
  /// failures are retried: those `retry.when` accepts, or with no `when`
  /// those [defaultRetryWhen] accepts. Use `RetryPolicy(times: 0)` for
  /// none. A `when` replaces the default rule, the idempotency check
  /// included; to also retry HTTP 500 for GET:
  ///
  /// ```dart
  /// Net(
  ///   retry: RetryPolicy(
  ///     times: 2,
  ///     when: (error) =>
  ///         Net.defaultRetryWhen(error) ||
  ///         (error is NetHttpError &&
  ///             error.status == 500 &&
  ///             error.method == 'GET'),
  ///   ),
  /// )
  /// ```
  final RetryPolicy retry;

  /// The longest a call may take in all, retries and their waits included
  /// (never less than the call's own timeout). A retry starts only when its
  /// wait ends before the deadline, and its timeout is cut to the time
  /// left. With the defaults (30 s timeout, 60 s deadline) a dead server
  /// fails a GET within 60 s, not after three full timeouts.
  final Duration deadline;

  /// Methods that may be sent twice without harm (GET, HEAD, PUT, DELETE,
  /// OPTIONS).
  static bool isIdempotent(NetRequest request) =>
      _safeMethods.contains(request.method);

  /// Which failures are retried when `retry.when` is null: a [NetError]
  /// of an idempotent method ([isIdempotent]) after a lost connection, a
  /// timeout, or HTTP 429 / 502 / 503 / 504. POST and PATCH are never
  /// retried unless your `retry.when` says so.
  static bool defaultRetryWhen(Object error) =>
      error is NetError &&
      _safeMethods.contains(error.method) &&
      switch (error) {
        NetOffline() || NetTimeout() => true,
        NetHttpError(:final status) =>
          status == 429 || status == 502 || status == 503 || status == 504,
        _ => false,
      };

  /// Run in order on every request.
  final List<Interceptor> interceptors;

  /// Keeps GET answers, or null for no cache.
  final NetCache? cache;

  /// When the server cannot be reached, answer a GET from the cache even
  /// if old (marked `stale`).
  final bool staleWhenOffline;

  /// The log tag.
  final String tag;

  /// The largest response body a call reads, in bytes, counted after
  /// decompression; past it the call fails with [NetTooLarge] and the
  /// connection is closed. A `content-length` above it fails before any
  /// body is read. Null means no limit. Applies to every call that reads
  /// the body whole (typed calls, [send], error bodies); [stream] bodies
  /// are limited only by `NetRequest.maxResponseBytes`. Override per call
  /// with `NetRequest.maxResponseBytes`.
  final int? maxResponseBytes;

  /// [maxResponseBytes] when none is given: 32 MiB.
  static const defaultMaxResponseBytes = 32 * 1024 * 1024;

  /// Whether identical GET and HEAD calls in flight share one network call
  /// (off by default; `NetRequest.shareInFlight` and the `shareInFlight`
  /// argument of [get] and [getList] override it per call).
  ///
  /// Identical means the same method, URL (query included), headers,
  /// timeout, `maxAge` and `maxResponseBytes`, with no body, no progress
  /// callback and no `extra` values. A call made while an identical one is
  /// in flight waits for that one's answer instead of sending its own; it
  /// runs no interceptors of its own (the first call ran them). Each caller
  /// gets its own [NetResponse] with its own copy of the bytes, and typed
  /// calls decode it each for themselves, so no two callers share a map or
  /// list. Each keeps its own cancel token and store task: cancelling one
  /// waiting caller fails only that caller; if the first call is cancelled
  /// the ones waiting on it send again. A failure (an HTTP error, offline)
  /// reaches every caller.
  ///
  /// With it on, a typed call reads its body whole before decoding (no
  /// decoding while the body arrives). Off, it costs nothing.
  final bool shareInFlight;

  /// Shared calls in flight, by [_shareKey].
  final Map<String, Future<NetResponse>> _inFlight = {};

  /// The timeouts of the calls in flight, on one shared timer.
  final _Timeouts _timeouts = _Timeouts();

  /// How many times [close] has run. A call that sees it change since it
  /// started stops with `NetCancelled` instead of sending again.
  int _closeCount = 0;

  /// Retry waits in progress; [close] wakes them.
  final Set<void Function()> _closeWaiters = {};

  /// Whether typed calls ([get], [getList], [post], ...) may decode the
  /// JSON body while it arrives, without keeping the bytes: true when no
  /// interceptor can look at the response (only `AuthInterceptor`s, whose
  /// `onResponse` passes it through). With a cache the bytes are stored, so
  /// the body is read whole first.
  final bool _decodesWhileReading;

  /// GET [path] and decode the JSON object with [as]; without [as] the
  /// decoded JSON (or null) is returned.
  Future<T> get<T>(
    String path, {
    Map<String, Object?> query = const {},
    Map<String, String> headers = const {},
    T Function(Map<String, dynamic> json)? as,
    CancelToken? cancel,
    Duration? timeout,
    Duration? maxAge,
    Progress? onReceive,
    bool? shareInFlight,
  }) => _decoded(
    NetRequest(
      'GET',
      path,
      query: query,
      headers: headers,
      cancel: cancel,
      timeout: timeout,
      maxAge: maxAge,
      onReceive: onReceive,
      shareInFlight: shareInFlight,
    ),
    _converter(as),
  );

  /// GET [path] and decode a JSON list, each item with [item].
  Future<List<T>> getList<T>(
    String path, {
    required T Function(Map<String, dynamic> json) item,
    Map<String, Object?> query = const {},
    Map<String, String> headers = const {},
    CancelToken? cancel,
    Duration? timeout,
    Duration? maxAge,
    bool? shareInFlight,
  }) async {
    final request = NetRequest(
      'GET',
      path,
      query: query,
      headers: headers,
      cancel: cancel,
      timeout: timeout,
      maxAge: maxAge,
      shareInFlight: shareInFlight,
    );
    return _decoded(
      request,
      (json) => [for (final e in json! as List) item(_object(e))],
      () => _ListOf<T>(item),
    );
  }

  /// POST [path]. Body: [json], [form], [bytes], or [files] (with [form]
  /// as the other fields).
  Future<T> post<T>(
    String path, {
    Object? json,
    Map<String, String>? form,
    List<int>? bytes,
    List<FormFile>? files,
    Map<String, Object?> query = const {},
    Map<String, String> headers = const {},
    T Function(Map<String, dynamic> json)? as,
    CancelToken? cancel,
    Duration? timeout,
    Progress? onSend,
    Progress? onReceive,
  }) => _withBody(
    'POST',
    path,
    json,
    form,
    bytes,
    files,
    query,
    headers,
    as,
    cancel,
    timeout,
    onSend,
    onReceive,
  );

  /// PUT [path]; body as for [post].
  Future<T> put<T>(
    String path, {
    Object? json,
    Map<String, String>? form,
    List<int>? bytes,
    List<FormFile>? files,
    Map<String, Object?> query = const {},
    Map<String, String> headers = const {},
    T Function(Map<String, dynamic> json)? as,
    CancelToken? cancel,
    Duration? timeout,
    Progress? onSend,
    Progress? onReceive,
  }) => _withBody(
    'PUT',
    path,
    json,
    form,
    bytes,
    files,
    query,
    headers,
    as,
    cancel,
    timeout,
    onSend,
    onReceive,
  );

  /// PATCH [path]; body as for [post].
  Future<T> patch<T>(
    String path, {
    Object? json,
    Map<String, String>? form,
    List<int>? bytes,
    List<FormFile>? files,
    Map<String, Object?> query = const {},
    Map<String, String> headers = const {},
    T Function(Map<String, dynamic> json)? as,
    CancelToken? cancel,
    Duration? timeout,
    Progress? onSend,
    Progress? onReceive,
  }) => _withBody(
    'PATCH',
    path,
    json,
    form,
    bytes,
    files,
    query,
    headers,
    as,
    cancel,
    timeout,
    onSend,
    onReceive,
  );

  /// DELETE [path]; an optional [json] body.
  Future<T> delete<T>(
    String path, {
    Object? json,
    Map<String, Object?> query = const {},
    Map<String, String> headers = const {},
    T Function(Map<String, dynamic> json)? as,
    CancelToken? cancel,
    Duration? timeout,
  }) => _withBody(
    'DELETE',
    path,
    json,
    null,
    null,
    null,
    query,
    headers,
    as,
    cancel,
    timeout,
    null,
    null,
  );

  /// HEAD [path]: status and headers only.
  Future<NetResponse> head(
    String path, {
    Map<String, Object?> query = const {},
    Map<String, String> headers = const {},
    CancelToken? cancel,
  }) => send(
    NetRequest('HEAD', path, query: query, headers: headers, cancel: cancel),
  );

  Future<T> _withBody<T>(
    String method,
    String path,
    Object? json,
    Map<String, String>? form,
    List<int>? bytes,
    List<FormFile>? files,
    Map<String, Object?> query,
    Map<String, String> headers,
    T Function(Map<String, dynamic> json)? as,
    CancelToken? cancel,
    Duration? timeout,
    Progress? onSend,
    Progress? onReceive,
  ) => _decoded(
    NetRequest(
      method,
      path,
      json: json,
      form: form,
      bytes: bytes,
      files: files,
      query: query,
      headers: headers,
      cancel: cancel,
      timeout: timeout,
      onSend: onSend,
      onReceive: onReceive,
    ),
    _converter(as),
  );

  static T Function(Object? json) _converter<T>(
    T Function(Map<String, dynamic> json)? as,
  ) => as == null ? (json) => json as T : (json) => as(_object(json));

  /// Sends [request] and turns the JSON body into a [T] with [convert].
  /// Without cache or response interceptors the body is decoded as it
  /// arrives: no copy of the bytes is kept, and decoding overlaps the
  /// download.
  ///
  /// [list], given for a list of models, makes the builder that turns each
  /// element into a model as soon as it is decoded (see [_ListOf]); the
  /// result is then that list, and [convert] is not used.
  Future<T> _decoded<T>(
    NetRequest request,
    T Function(Object? json) convert, [
    _ListOf<Object?> Function()? list,
  ]) {
    // `then`, not `await`: a failure (a cancel above all) reaches the
    // caller as it is, not thrown and caught once more in this frame.
    if (!_decodesWhileReading || cache != null || _shares(request)) {
      return send(request).then((response) => _decode(response, convert));
    }
    return _run(
      request,
      list == null
          ? _onceJson
          : (request, limit, early) => _onceJson(request, limit, early, list()),
      null,
    ).then((body) {
      final failure = body.error;
      if (failure == null) {
        if (body.mapped) return body.json as T;
        try {
          return convert(body.json);
        } catch (error, stackTrace) {
          throw _decodeFailed(body.request, body.url, error, stackTrace);
        }
      }
      throw _decodeFailed(body.request, body.url, failure, body.stackTrace!);
    });
  }

  NetDecodeError _decodeFailed(
    NetRequest request,
    Uri url,
    Object error,
    StackTrace stackTrace,
  ) {
    final failure = NetDecodeError(request.method, url, error, stackTrace);
    _report(failure, request);
    return failure;
  }

  static Map<String, dynamic> _object(Object? json) =>
      json is Map<String, dynamic> ? json : (json! as Map).cast();

  T _decode<T>(NetResponse response, T Function(Object? json) convert) {
    try {
      return convert(response.json);
    } catch (error, stackTrace) {
      throw _decodeFailed(response.request, response.url, error, stackTrace);
    }
  }

  /// Sends [request] and reads the whole body. Fails with a [NetError] for
  /// a status outside 200-299, after retries and interceptors.
  Future<NetResponse> send(NetRequest request) => _shares(request)
      ? _sendShared(request)
      : _run(request, _once, _staleAnswer);

  /// Whether [request] may share a call in flight ([shareInFlight]).
  bool _shares(NetRequest request) {
    if (!(request.shareInFlight ?? shareInFlight)) return false;
    final method = request.method;
    return (method == 'GET' || method == 'HEAD') &&
        request.json == null &&
        request.bytes == null &&
        request.form == null &&
        request.files == null &&
        request.onSend == null &&
        request.onReceive == null &&
        request.extra.isEmpty;
  }

  /// What makes two shareable requests identical.
  String _shareKey(NetRequest request) {
    final names = request.headers.keys.toList()..sort();
    final key = StringBuffer()
      ..write(request.method)
      ..write(' ')
      ..write(_url(request))
      ..write(' ')
      ..write(request.timeout?.inMicroseconds)
      ..write(' ')
      ..write(request.maxAge?.inMicroseconds)
      ..write(' ')
      ..write(request.maxResponseBytes);
    for (final name in names) {
      key
        ..write('\n')
        ..write(name)
        ..write(':')
        ..write(request.headers[name]);
    }
    return key.toString();
  }

  /// [send] for a shareable request: the first of identical calls sends,
  /// the others wait for its answer and get a copy.
  Future<NetResponse> _sendShared(NetRequest request) async {
    final key = _shareKey(request);
    final running = _inFlight[key];
    if (running == null) {
      final future = _run(request, _once, _staleAnswer);
      _inFlight[key] = future;
      void done() {
        if (identical(_inFlight[key], future)) _inFlight.remove(key);
      }

      future.then((_) => done(), onError: (Object _) => done()).ignore();
      return future;
    }
    final token = request.cancel;
    if (inCancelledRun || (token?.isCancelled ?? false)) {
      throw _cancelled(request);
    }
    final closes = _closeCount;
    final out = Completer<NetResponse>();
    var cancelledHere = false;
    void stop() {
      if (out.isCompleted) return;
      cancelledHere = true;
      out.completeError(_cancelled(request));
    }

    final removeRunListener = onRunCancel(stop);
    final removeTokenListener = token?._listen(stop);
    unawaited(
      running.then(
        (response) {
          if (!out.isCompleted) out.complete(response);
        },
        onError: (Object e, StackTrace s) {
          if (!out.isCompleted) out.completeError(e, s);
        },
      ),
    );
    final NetResponse shared;
    try {
      shared = await out.future;
    } on NetCancelled {
      // The first caller was cancelled, not this one: send again, unless
      // close() ran meanwhile (then this call fails too and sends nothing).
      if (cancelledHere || inCancelledRun || (token?.isCancelled ?? false)) {
        rethrow;
      }
      if (_closeCount != closes) throw _cancelled(request);
      return _sendShared(request);
    } finally {
      removeRunListener?.call();
      removeTokenListener?.call();
    }
    return NetResponse(
      request: request,
      url: shared.url,
      status: shared.status,
      headers: Map.of(shared.headers),
      bytes: Uint8List.fromList(shared.bytes),
      fromCache: shared.fromCache,
      stale: shared.stale,
      elapsed: shared.elapsed,
    );
  }

  /// Sends [request] with interceptors, retries within [deadline], and the
  /// stale-cache [fallback].
  ///
  /// With a cancel token the caller's future is a separate one that a
  /// cancel fails at once (in the cancel's own turn, right before the
  /// socket is closed): the attempt's own frames unwind after the caller
  /// already has its `NetCancelled`, unseen.
  Future<T> _run<T>(
    NetRequest request,
    Future<T> Function(
      NetRequest request,
      Duration limit,
      Completer<Object?>? early,
    )
    once,
    Future<T?> Function(NetError error, NetRequest request)? fallback,
  ) {
    if (request.cancel == null) {
      return _attempts(request, once, fallback, null);
    }
    final out = Completer<T>();
    _attempts(request, once, fallback, out).then(
      (value) {
        if (!out.isCompleted) {
          out.complete(value);
        } else if (value is NetStream) {
          // The caller already has its NetCancelled: nobody else can end
          // this stream, which would keep its call (and the timeout timer)
          // alive until the deadline.
          unawaited(value.body.listen(null, onError: (Object _) {}).cancel());
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!out.isCompleted) out.completeError(error, stack);
      },
    );
    return out.future;
  }

  Future<T> _attempts<T>(
    NetRequest request,
    Future<T> Function(
      NetRequest request,
      Duration limit,
      Completer<Object?>? early,
    )
    once,
    Future<T?> Function(NetError error, NetRequest request)? fallback,
    Completer<Object?>? early,
  ) async {
    final perCall = request.timeout ?? timeout;
    final budget = deadline > perCall ? deadline : perCall;
    // The budget counts from the start of the call, the first attempt
    // included.
    final clock = Stopwatch()..start();
    var current = request;
    var recovered = false;
    final closes = _closeCount;
    for (var attempt = 0; ; attempt++) {
      var limit = perCall;
      final left = budget - clock.elapsed;
      if (left < limit) limit = left;
      try {
        // Closed since the call started (in a retry wait, an interceptor):
        // no new attempt goes out.
        if (_closeCount != closes) throw _cancelled(current);
        return await once(current, limit, early);
      } on NetError catch (error) {
        if (error is NetCancelled) {
          _report(error, current);
          rethrow;
        }
        if (!recovered) {
          NetRequest? again;
          for (final interceptor in interceptors) {
            again = await interceptor.onError(error, current);
            if (again != null) break;
          }
          if (again != null && budget - clock.elapsed > Duration.zero) {
            recovered = true;
            current = again.copyWith().._resent = true;
            attempt--;
            continue;
          }
        } else {
          // The re-sent call failed: every interceptor hears of it; it is
          // not sent again by them.
          for (final interceptor in interceptors) {
            await interceptor.onError(error, current);
          }
        }
        // Closed while this attempt ran (or while an interceptor heard of
        // its error): the call fails with NetCancelled; a closed Net never
        // serves a stale answer or reports the closed transport's error.
        if (_closeCount != closes) {
          final cancelled = _cancelled(current);
          _report(cancelled, current);
          throw cancelled;
        }
        final answer =
            fallback == null ? null : await fallback(error, current);
        // Closed while the fallback read the cache: no stale answer either.
        if (_closeCount != closes) {
          final cancelled = _cancelled(current);
          _report(cancelled, current);
          throw cancelled;
        }
        if (answer != null) return answer;
        final wait = _retryDelay(error, attempt);
        if (wait != null && clock.elapsed + wait < budget) {
          if (Lucia.logger.enabled(LogLevel.debug)) {
            Lucia.logger.log(
              LogLevel.debug,
              'retry ${current.method} ${_safePath(current)} in '
              '${wait.inMilliseconds} ms (${error.runtimeType})',
              tag: tag,
            );
          }
          await _wait(wait, current);
          continue;
        }
        _report(error, current);
        rethrow;
      }
    }
  }

  /// Waits [wait] before a retry; a cancel (token, task restart, store
  /// disposed) ends the wait at once with `NetCancelled`.
  Future<void> _wait(Duration wait, NetRequest request) async {
    final token = request.cancel;
    if (inCancelledRun || (token?.isCancelled ?? false)) {
      throw _cancelled(request);
    }
    final done = Completer<void>();
    void wake() {
      if (!done.isCompleted) done.complete();
    }

    // The OS wakes a timer a millisecond or two after it is due. The first
    // timer is set [_retryEarly] short and the real clock decides: once
    // [wait] has passed the retry goes; a remainder under a millisecond
    // runs on zero-length timers. So the retry starts close to [wait],
    // never before it. A timer far ahead of the real clock means time is
    // simulated (fake_async): the rest is waited out on its timers, so the
    // total there is exactly [wait] too.
    final exact = wait <= _retryEarly * 2;
    final early = exact ? wait : wait - _retryEarly;
    final clock = Stopwatch()..start();
    late Timer timer;
    void check() {
      final elapsed = clock.elapsedMicroseconds;
      final left = wait.inMicroseconds - elapsed;
      if (left <= 0) {
        wake();
      } else if (elapsed < early.inMicroseconds ~/ 2) {
        timer = Timer(wait - early, wake);
      } else {
        timer = Timer(Duration(microseconds: left), check);
      }
    }

    timer = Timer(early, exact ? wake : check);
    final removeRunListener = onRunCancel(wake);
    final removeTokenListener = token?._listen(wake);
    // Net.close ends the wait too; the caller sees the close and stops.
    _closeWaiters.add(wake);
    await done.future;
    _closeWaiters.remove(wake);
    timer.cancel();
    removeRunListener?.call();
    removeTokenListener?.call();
    if (inCancelledRun || (token?.isCancelled ?? false)) {
      throw _cancelled(request);
    }
  }

  /// How much earlier than due the first retry timer is set.
  static const _retryEarly = Duration(microseconds: 2500);

  NetCancelled _cancelled(NetRequest request) =>
      NetCancelled(request.method, _url(request));

  static const _safeMethods = {'GET', 'HEAD', 'PUT', 'DELETE', 'OPTIONS'};

  Duration? _retryDelay(NetError error, int attempt) {
    if (attempt >= retry.times || !_retries(error)) return null;
    if (error is NetHttpError) {
      final after = int.tryParse(error.headers['retry-after'] ?? '');
      if (after != null) return Duration(seconds: min(after, 60));
    }
    return retry.delay * pow(2, attempt).toInt();
  }

  /// Whether `retry.when` (else [defaultRetryWhen]) accepts [error]. If
  /// `when` throws, that error is logged and [error] is not retried.
  bool _retries(NetError error) {
    final when = retry.when;
    if (when == null) return defaultRetryWhen(error);
    try {
      return when(error);
    } catch (whenError, stackTrace) {
      Lucia.logger.log(
        LogLevel.error,
        'retry.when threw for ${error.method} ${error.url.path}',
        tag: tag,
        error: whenError,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  Future<NetResponse?> _staleAnswer(NetError error, NetRequest request) async {
    final cache = this.cache;
    if (!staleWhenOffline ||
        cache == null ||
        request.method != 'GET' ||
        (error is! NetOffline && error is! NetTimeout)) {
      return null;
    }
    request = _interceptedFor[error] ?? request;
    if (_ranged(request)) return null;
    final url = _url(request);
    final entry = await cache.read(url.toString());
    if (entry == null || entry.status == 206) return null;
    Lucia.logger.log(
      LogLevel.warn,
      'GET ${_safePath(request)}: ${error.runtimeType}, using cached answer '
      'from ${entry.storedAt.toIso8601String()}',
      tag: tag,
    );
    return NetResponse(
      request: request,
      url: url,
      status: entry.status,
      headers: entry.headers,
      bytes: entry.body,
      fromCache: true,
      stale: true,
    );
  }

  /// Opens a WebSocket to [path] (joined to [baseUrl], `http` becoming
  /// `ws` and `https` `wss`; a full `ws://` or `wss://` URL is used as is).
  ///
  /// Before every connect, reconnects included, the client's [headers] and
  /// [headers] given here are sent, after every interceptor's `onRequest`
  /// ran on a GET to [path] (so `AuthInterceptor` puts in the current
  /// token). Browsers send no custom headers on a WebSocket.
  ///
  /// ```dart
  /// final live = net.socket('/prices');
  /// live.typed(Price.fromJson).listen(prices.add);
  /// ```
  ///
  /// See [NetSocket] for [reconnect], [maxDelay], [pingInterval],
  /// [queueLimit], [reconnectJitter] and [stableAfter]. Use an `https`
  /// base URL (so `wss://`) when the headers carry credentials.
  NetSocket socket(
    String path, {
    Map<String, Object?> query = const {},
    Map<String, String> headers = const {},
    Iterable<String>? protocols,
    RetryPolicy reconnect = NetSocket.defaultReconnect,
    Duration maxDelay = const Duration(seconds: 30),
    Duration? pingInterval = const Duration(seconds: 20),
    int queueLimit = 1000,
    double reconnectJitter = 0.5,
    Duration stableAfter = const Duration(seconds: 5),
  }) {
    final request = NetRequest('GET', path, query: query, headers: headers);
    final http = _url(request);
    final url = switch (http.scheme) {
      'http' => http.replace(scheme: 'ws'),
      'https' => http.replace(scheme: 'wss'),
      _ => http,
    };
    return NetSocket(
      url,
      protocols: protocols,
      reconnect: reconnect,
      maxDelay: maxDelay,
      connectTimeout: timeout,
      pingInterval: pingInterval,
      queueLimit: queueLimit,
      reconnectJitter: reconnectJitter,
      stableAfter: stableAfter,
      tag: tag,
      headersForConnect: () {
        Map<String, String> merged(NetRequest r) => {
          for (final MapEntry(:key, :value) in this.headers.entries)
            if (key != 'accept') key: value,
          ...r.headers,
        };
        final ready = _requested(request);
        return ready is Future<NetRequest> ? ready.then(merged) : merged(ready);
      },
    );
  }

  /// Sends [request] and returns as soon as the headers arrive; the body
  /// is read as it comes (FR-51). For big downloads. Interceptors (auth
  /// refresh on 401 included) and retries apply until the headers arrive;
  /// once body bytes flow, a failure ends the stream. No cache.
  Future<NetStream> stream(NetRequest request) =>
      _run(request, _streamOnce, null);

  Future<NetStream> _streamOnce(
    NetRequest original,
    Duration limit,
    Completer<Object?>? early,
  ) async {
    final closes = _closeCount;
    final requested = _requested(original);
    final current = requested is Future<NetRequest>
        ? await requested
        : requested;
    if (_closeCount != closes) throw _cancelled(current);
    final call = _Call(this, current, _url(current), limit, early);
    try {
      final response = await call.start();
      if (response.status < 200 || response.status > 299) {
        final body = await call.readAll(response);
        throw NetHttpError(
          current.method,
          call.url,
          response.status,
          utf8.decode(body, allowMalformed: true),
          response.headers,
        );
      }
      return NetStream._(
        call.url,
        response.status,
        response.headers,
        response.contentLength,
        call.streamBody(response),
      );
    } catch (_) {
      // Any error (a body jsonEncode rejects, a transport that throws
      // synchronously) ends the call, so its timeout timer stops.
      call.end();
      rethrow;
    }
  }

  Future<NetResponse> _once(
    NetRequest original,
    Duration limit,
    Completer<Object?>? early,
  ) async {
    var request = original;
    final closes = _closeCount;
    final requested = _requested(request);
    request = requested is Future<NetRequest> ? await requested : requested;
    if (_closeCount != closes) throw _cancelled(request);
    final intercepted = request;
    final url = _url(request);
    final cache = request.method == 'GET' && !_ranged(request)
        ? this.cache
        : null;
    final key = cache == null ? '' : url.toString();
    var cached = cache == null ? null : await cache.read(key);
    // Closed while the cache was read: nothing is sent or served.
    if (_closeCount != closes) throw _cancelled(request);
    // A partial answer is never served as the whole resource.
    if (cached != null && cached.status == 206) cached = null;
    if (cached != null && _fresh(cached, request)) {
      Lucia.logger.log(
        LogLevel.debug,
        'GET ${_safePath(request)} ${cached.status} (cache)',
        tag: tag,
      );
      return _intercepted(
        NetResponse(
          request: request,
          url: url,
          status: cached.status,
          headers: cached.headers,
          bytes: cached.body,
          fromCache: true,
        ),
      );
    }
    if (cached != null) {
      final etag = cached.etag;
      final modified = cached.lastModified;
      request = request.copyWith(
        headers: {
          ...request.headers,
          if (etag != null) 'if-none-match': etag,
          if (modified != null) 'if-modified-since': modified,
        },
      );
    }
    final call = _Call(this, request, url, limit, early);
    try {
      final response = await call.start();
      final body = await call.readAll(response);
      final elapsed = Duration(microseconds: _Timeouts.now - call.startedAt);
      if (response.status == 304 && cached != null) {
        final refreshed = CacheEntry(
          status: cached.status,
          headers: cached.headers,
          body: cached.body,
          storedAt: DateTime.now(),
        );
        await cache!.write(key, refreshed);
        _logDone(request, 304, elapsed, note: 'not modified');
        return await _intercepted(
          NetResponse(
            request: request,
            url: url,
            status: cached.status,
            headers: cached.headers,
            bytes: cached.body,
            fromCache: true,
            elapsed: elapsed,
          ),
        );
      }
      if (response.status < 200 || response.status > 299) {
        throw NetHttpError(
          request.method,
          url,
          response.status,
          utf8.decode(body, allowMalformed: true),
          response.headers,
        );
      }
      if (cache != null &&
          response.status != 206 &&
          !(response.headers['cache-control'] ?? '').contains('no-store')) {
        await cache.write(
          key,
          CacheEntry(
            status: response.status,
            headers: response.headers,
            body: body,
            storedAt: DateTime.now(),
          ),
        );
      }
      _logDone(request, response.status, elapsed);
      final answer = _intercepted(
        NetResponse(
          request: request,
          url: url,
          status: response.status,
          headers: response.headers,
          bytes: body,
          elapsed: elapsed,
        ),
      );
      return answer is Future<NetResponse> ? await answer : answer;
    } on NetError catch (error) {
      _interceptedFor[error] = intercepted;
      rethrow;
    } finally {
      call.end();
    }
  }

  /// The request after `onRequest` interceptors that failed with an error,
  /// so the stale fallback reads the cache under the URL it was written to.
  static final Expando<NetRequest> _interceptedFor = Expando();

  static bool _ranged(NetRequest request) {
    for (final name in request.headers.keys) {
      if (name.toLowerCase() == 'range') return true;
    }
    return false;
  }

  /// One attempt of a typed call without cache or response interceptors:
  /// a 2xx UTF-8 JSON body is decoded as it arrives. Any other answer goes
  /// the [_once] way (an error status throws; another charset is read
  /// whole and decoded by [NetResponse.json]).
  Future<_JsonBody> _onceJson(
    NetRequest original,
    Duration limit,
    Completer<Object?>? early, [
    _ListOf<Object?>? list,
  ]) async {
    final closes = _closeCount;
    final requested = _requested(original);
    final request = requested is Future<NetRequest>
        ? await requested
        : requested;
    if (_closeCount != closes) throw _cancelled(request);
    final url = _url(request);
    final call = _Call(this, request, url, limit, early);
    try {
      final response = await call.start();
      final status = response.status;
      if (status < 200 || status > 299) {
        final body = await call.readAll(response);
        throw NetHttpError(
          request.method,
          url,
          status,
          utf8.decode(body, allowMalformed: true),
          response.headers,
        );
      }
      _JsonBody result;
      if (!identical(
        NetResponse._encodingOf(response.headers['content-type']),
        utf8,
      )) {
        // Another charset: decode the whole body as before.
        final answer = NetResponse(
          request: request,
          url: url,
          status: status,
          headers: response.headers,
          bytes: await call.readAll(response),
        );
        try {
          result = _JsonBody(request, url, answer.json, null, null);
        } catch (error, stackTrace) {
          result = _JsonBody(request, url, null, error, stackTrace);
        }
      } else {
        result = await call.readJson(response, list);
      }
      _logDone(
        request,
        status,
        Duration(microseconds: _Timeouts.now - call.startedAt),
      );
      return result;
    } finally {
      call.end();
    }
  }

  /// Runs every `onRequest`; synchronous ones without a microtask hop.
  FutureOr<NetRequest> _requested(NetRequest request, [int from = 0]) {
    var current = request;
    for (var i = from; i < interceptors.length; i++) {
      final next = interceptors[i].onRequest(current);
      if (next is Future<NetRequest>) {
        return next.then((value) => _requested(value, i + 1));
      }
      current = next;
    }
    return current;
  }

  /// Runs every `onResponse`; synchronous ones without a microtask hop.
  FutureOr<NetResponse> _intercepted(NetResponse response, [int from = 0]) {
    var current = response;
    for (var i = from; i < interceptors.length; i++) {
      final next = interceptors[i].onResponse(current);
      if (next is Future<NetResponse>) {
        return next.then((value) => _intercepted(value, i + 1));
      }
      current = next;
    }
    return current;
  }

  bool _fresh(CacheEntry entry, NetRequest request) {
    final maxAge = request.maxAge ?? _maxAgeHeader(entry.headers);
    if (maxAge == null) return false;
    return DateTime.now().difference(entry.storedAt) < maxAge;
  }

  static Duration? _maxAgeHeader(Map<String, String> headers) {
    final control = headers['cache-control'] ?? '';
    if (control.contains('no-cache')) return null;
    final match = RegExp(r'max-age=(\d+)').firstMatch(control);
    if (match == null) return null;
    // RFC 9111 §1.2.2: a value too large to hold is taken as 2^31 seconds.
    const most = 2147483648;
    final seconds = int.tryParse(match[1]!) ?? most;
    return Duration(seconds: seconds > most ? most : seconds);
  }

  Uri _url(NetRequest request) {
    final path = request.path;
    final base =
        path.startsWith('http://') ||
            path.startsWith('https://') ||
            path.startsWith('ws://') ||
            path.startsWith('wss://')
        ? Uri.parse(path)
        : Uri.parse(
            baseUrl.endsWith('/') && path.startsWith('/')
                ? '$baseUrl${path.substring(1)}'
                : (baseUrl.isEmpty ||
                      baseUrl.endsWith('/') ||
                      path.startsWith('/') ||
                      path.isEmpty)
                ? '$baseUrl$path'
                : '$baseUrl/$path',
          );
    if (request.query.isEmpty) return base;
    final query = <String, List<String>>{...base.queryParametersAll};
    for (final MapEntry(:key, :value) in request.query.entries) {
      if (value == null) continue;
      query[key] = value is Iterable
          ? [
              for (final v in value)
                if (v != null) '$v',
            ]
          : ['$value'];
    }
    return query.isEmpty ? base : base.replace(queryParameters: query);
  }

  /// The path without query, for logs (queries may hold personal data).
  String _safePath(NetRequest request) => _url(request).path;

  void _logDone(
    NetRequest request,
    int status,
    Duration elapsed, {
    String? note,
  }) {
    if (!Lucia.logger.enabled(LogLevel.debug)) return;
    Lucia.logger.log(
      LogLevel.debug,
      '${request.method} ${_safePath(request)} $status '
      '(${elapsed.inMilliseconds} ms${note == null ? '' : ', $note'})',
      tag: tag,
    );
  }

  /// Logs a failure; records bugs and server faults with crash reporting.
  /// Expected conditions (offline, timeout, cancelled, 4xx) are warnings.
  void _report(NetError error, NetRequest request) {
    // A cancel is routine: nothing is built unless debug logs are on.
    if (error is NetCancelled && !Lucia.logger.enabled(LogLevel.debug)) {
      return;
    }
    final path = _safePath(request);
    final context = <String, Object?>{
      'method': request.method,
      'path': path,
      if (error is NetHttpError) 'status': error.status,
    };
    switch (error) {
      case NetCancelled():
        Lucia.logger.log(
          LogLevel.debug,
          '${request.method} $path cancelled',
          tag: tag,
        );
      case NetOffline() || NetTimeout():
        Lucia.logger.log(
          LogLevel.warn,
          '${request.method} $path: ${error.message}',
          tag: tag,
          data: context,
        );
      case NetHttpError(isServerError: false):
        Lucia.logger.log(
          LogLevel.warn,
          '${request.method} $path: HTTP ${error.status}',
          tag: tag,
          data: context,
        );
      case NetHttpError():
        Lucia.recordError(
          error,
          StackTrace.current,
          reason: '${request.method} $path: HTTP ${error.status}',
          context: context,
        );
      case NetTooLarge():
        Lucia.recordError(
          error,
          StackTrace.current,
          reason: '${request.method} $path: ${error.message}',
          context: context,
        );
      case NetDecodeError(:final stackTrace) ||
          NetUnexpected(:final stackTrace):
        Lucia.recordError(
          error,
          stackTrace,
          reason: '${request.method} $path: ${error.message}',
          context: context,
        );
    }
  }

  /// Closes the transport and stops the timeout timer. Calls in flight
  /// fail with `NetCancelled`.
  void close() {
    _closeCount++;
    transport.close();
    _timeouts.close();
    for (final wake in _closeWaiters.toList()) {
      wake();
    }
  }
}

/// One trip to the server: body encoding, cancellation, timeout, progress.
final class _Call {
  _Call(this.net, this.request, this.url, this.limit, this._early);

  final Net net;
  final NetRequest request;
  final Uri url;

  /// The timeout of this attempt.
  final Duration limit;

  /// The caller's future when it has a cancel token (see `Net._run`).
  final Completer<Object?>? _early;

  /// The largest body this call reads whole, or null for no limit.
  late final int? _maxBytes = request.maxResponseBytes ?? net.maxResponseBytes;

  /// The [NetTooLarge] for this call.
  NetTooLarge _tooLarge(int max) => NetTooLarge(request.method, url, max);

  /// A `content-length` already past [max] (a body is coming): the body is
  /// dropped unread, which closes the connection, and the call fails.
  /// HEAD, 204 and 304 answers carry no body whatever their header says.
  Future<T>? _rejectLength<T>(TransportResponse response, int max) {
    final total = response.contentLength;
    if (total == null ||
        total <= max ||
        request.method == 'HEAD' ||
        response.status == 204 ||
        response.status == 304) {
      return null;
    }
    unawaited(response.body.listen(null, onError: (Object _) {}).cancel());
    return Future<T>.error(_tooLarge(max));
  }

  // Synchronous: a stop reaches the transport (which closes the socket)
  // and the waiting call in the same turn.
  final Completer<NetError> _stop = Completer<NetError>.sync();

  /// When this attempt times out, in [_Timeouts.now] microseconds.
  int _deadline = 0;

  /// When this attempt started, in [_Timeouts.now] microseconds.
  int get startedAt => _deadline - limit.inMicroseconds;
  void Function()? _removeRunListener;
  void Function()? _removeTokenListener;
  bool _ended = false;

  /// Sends the request; completes when the status and headers arrive. A
  /// call already cancelled throws at once.
  Future<TransportResponse> start() {
    if (inCancelledRun || (request.cancel?.isCancelled ?? false)) {
      throw NetCancelled(request.method, url);
    }
    _removeRunListener = onRunCancel(_cancel);
    _removeTokenListener = request.cancel?._listen(_cancel);
    net._timeouts.add(this);
    final (headers, body, length) = _encode();
    final send = net.transport.send(
      TransportRequest(
        method: request.method,
        url: url,
        headers: {...net.headers, ...headers, ...request.headers},
        body: body,
        contentLength: length,
        abort: _stop.future,
      ),
    );
    return _race(send);
  }

  void _cancel() => _halt(NetCancelled(request.method, url));

  void _timedOut() => _halt(NetTimeout(request.method, url, limit));

  /// Why the call was stopped (cancel or timeout), once it was.
  NetError? _reason;

  void _halt(NetError error) {
    if (_stop.isCompleted) return;
    _reason = error;
    // A cancel is final (never retried): the caller hears of it first,
    // in the next microtask, while the socket is closed right below.
    final early = _early;
    if (early != null &&
        !_ended &&
        error is NetCancelled &&
        !early.isCompleted) {
      early.completeError(error);
    }
    _stop.complete(error);
  }

  /// [work], unless the call is stopped (timeout or cancel) first: the
  /// transport hears of a stop only through `_stop`, so the stop wins.
  Future<T> _race<T>(Future<T> work) {
    final out = Completer<T>();
    work.then(
      (value) {
        if (!out.isCompleted) out.complete(value);
      },
      onError: (Object e, StackTrace s) {
        if (!out.isCompleted) out.completeError(_failure(e, s), s);
      },
    );
    _stopped.then((reason) {
      if (!out.isCompleted) out.completeError(reason);
    });
    return out.future;
  }

  /// What a failure of the transport or the body becomes. Once stopped,
  /// the stop's reason wins over what the transport made of it (it may
  /// hear of the stop first).
  Object _failure(Object e, StackTrace s) =>
      _reason ??
      (e is NetError
          ? e
          : e is TimeoutException
          ? NetTimeout(request.method, url, limit)
          : NetUnexpected(request.method, url, e, s));

  /// Reads [body] to the end, giving each chunk to [onChunk], and completes
  /// with [result] (the same as `_race(body.forEach(onChunk).then(...))`,
  /// with one future instead of three). A stop (timeout or cancel) wins.
  Future<T> _read<T>(
    Stream<List<int>> body,
    void Function(List<int> chunk) onChunk,
    FutureOr<T> Function() result,
  ) {
    final out = Completer<T>();
    void fail(Object e, StackTrace s) {
      if (!out.isCompleted) out.completeError(_failure(e, s), s);
    }

    late final StreamSubscription<List<int>> source;
    source = body.listen(
      (chunk) {
        try {
          onChunk(chunk);
        } catch (e, s) {
          // As forEach does when its action throws.
          unawaited(source.cancel());
          fail(e, s);
        }
      },
      onError: fail,
      onDone: () {
        if (out.isCompleted) return;
        try {
          out.complete(result());
        } catch (e, s) {
          fail(e, s);
        }
      },
      cancelOnError: true,
    );
    _stopped.then((reason) {
      if (!out.isCompleted) out.completeError(reason);
    });
    return out.future;
  }

  /// `_stop.future`, listened to once however many races there are.
  late final Future<NetError> _stopped = _stop.future;

  /// Reads the whole body into one [Uint8List]. With a known length each
  /// chunk is copied into a buffer of that size as it arrives and dropped,
  /// so the body is held once; otherwise chunks are kept and joined once
  /// (a single chunk is returned as is).
  Future<Uint8List> readAll(TransportResponse response) {
    final max = _maxBytes;
    if (max != null) {
      final rejected = _rejectLength<Uint8List>(response, max);
      if (rejected != null) return rejected;
    }
    // No body reads past [cap]: the check is on the overflow and unknown-
    // length paths only, so a body within its content-length costs nothing.
    final cap = max ?? _unlimited;
    final total = response.contentLength;
    final onReceive = request.onReceive;
    if (total != null && total > 0 && total <= _maxPreallocated) {
      final buffer = Uint8List(total);
      var length = 0;
      BytesBuilder? overflow;
      return _read(
        response.body,
        (chunk) {
          final end = length + chunk.length;
          if (overflow == null && end <= total) {
            buffer.setRange(length, end, chunk);
          } else {
            // More than the header said: keep going without the buffer.
            if (end > cap) throw _tooLarge(cap);
            (overflow ??= BytesBuilder(
              copy: false,
            )..add(Uint8List.sublistView(buffer, 0, length))).add(chunk);
          }
          length = end;
          onReceive?.call(length, total);
        },
        () {
          final more = overflow;
          if (more != null) return more.takeBytes();
          // Fewer bytes than the header said: a copy of what came.
          return length == total ? buffer : buffer.sublist(0, length);
        },
      );
    }
    final bytes = BytesBuilder(copy: false);
    return _read(
      response.body,
      onReceive == null
          ? (chunk) {
              if (bytes.length + chunk.length > cap) throw _tooLarge(cap);
              bytes.add(chunk);
            }
          : (chunk) {
              if (bytes.length + chunk.length > cap) throw _tooLarge(cap);
              bytes.add(chunk);
              onReceive(bytes.length, total);
            },
      bytes.takeBytes,
    );
  }

  /// Reads a JSON body. On a slow link it is decoded while it arrives, in
  /// steps of at least [_decodeStep] bytes, so most of the decoding is done
  /// by the time the last byte comes; when the bytes come faster than
  /// [_slowStep] per step (a fast link, or a small body) it is decoded once
  /// at the end, which costs the least. With a known length the bytes go
  /// into one buffer of that size, as in [readAll]. A body that is not
  /// valid UTF-8 JSON is still read to the end (the connection stays
  /// reusable) and its error returned. An empty body is null.
  ///
  /// With [list] (a list of models) and a known length under
  /// [_parallelFrom], the body is read element by element instead (see
  /// [_readList]).
  Future<_JsonBody> readJson(
    TransportResponse response, [
    _ListOf<Object?>? list,
  ]) {
    final max = _maxBytes;
    if (max != null) {
      final rejected = _rejectLength<_JsonBody>(response, max);
      if (rejected != null) return rejected;
    }
    final cap = max ?? _unlimited;
    final total = response.contentLength;
    final onReceive = request.onReceive;
    if (list != null && total != null && total > 0 && total < _parallelFrom) {
      final reader = jsonElementReader(total, list.add);
      if (reader != null) {
        return _readList(response, list, reader, total, cap, onReceive);
      }
    }
    final sink = _ValueSink();
    Sink<List<int>>? input;
    var received = 0;
    var stepStarted = _Timeouts.now;
    Object? error;
    StackTrace? stackTrace;
    Object? value;
    // Each step is a list of its own: the VM's chunked JSON parser must not
    // be given one buffer again at another offset.
    void feed(Uint8List bytes) {
      if (error != null) return;
      try {
        (input ??= NetResponse._utf8Json.startChunkedConversion(
          sink,
        )).add(bytes);
      } catch (e, s) {
        error = e;
        stackTrace = s;
      }
    }

    // Whether the bytes of this step came slowly enough to decode them now.
    bool slow() {
      final now = _Timeouts.now;
      final isSlow = now - stepStarted >= _slowStep;
      stepStarted = now;
      return isSlow;
    }

    FutureOr<_JsonBody> finish(Uint8List rest) {
      if (received > 0 && error == null) {
        try {
          final started = input;
          if (started == null) {
            // A very large array arrived fast (nothing decoded yet): on
            // several cores. Below [_parallelFrom] one pass here costs the
            // least CPU and is still faster than the SDK decoder.
            final parallel = rest.length >= _parallelFrom
                ? decodeUtf8JsonInParallel(rest)
                : null;
            if (parallel != null) {
              return parallel.then(
                (v) => _JsonBody(request, url, v, null, null),
                onError: (Object e, StackTrace s) =>
                    _JsonBody(request, url, null, e, s),
              );
            }
            value = decodeUtf8Json(rest);
          } else {
            if (rest.isNotEmpty) started.add(rest);
            started.close();
            value = sink.value;
          }
        } catch (e, s) {
          error = e;
          stackTrace = s;
        }
      }
      return _JsonBody(
        request,
        url,
        error == null ? value : null,
        error,
        stackTrace,
      );
    }

    if (total != null && total > 0 && total <= _maxPreallocated) {
      final buffer = Uint8List(total);
      var fed = 0;
      var overflow = false;
      return _read(
        response.body,
        (chunk) {
          final end = received + chunk.length;
          if (!overflow && end <= total) {
            buffer.setRange(received, end, chunk);
            if (end - fed >= _decodeStep && slow()) {
              feed(Uint8List.sublistView(buffer, fed, end));
              fed = end;
            }
          } else {
            // More than the header said: pass the rest on as it comes.
            if (end > cap) throw _tooLarge(cap);
            if (!overflow && fed < received) {
              feed(Uint8List.sublistView(buffer, fed, received));
            }
            overflow = true;
            fed = total;
            feed(chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
          }
          received = end;
          onReceive?.call(received, total);
        },
        () => finish(
          !overflow && fed < received
              ? Uint8List.sublistView(buffer, fed, received)
              : Uint8List(0),
        ),
      );
    }
    final pending = BytesBuilder(copy: false);
    return _read(response.body, (chunk) {
      received += chunk.length;
      if (received > cap) throw _tooLarge(cap);
      pending.add(chunk);
      if (pending.length >= _decodeStep && slow()) feed(pending.takeBytes());
      onReceive?.call(received, total);
    }, () => finish(pending.takeBytes()));
  }

  /// Reads a JSON array body of [total] bytes into [list], element by
  /// element: each element becomes a model as soon as it is decoded and its
  /// map is dropped, so the decoded tree of the whole body is never held
  /// (less memory, and the maps die young, which the garbage collector
  /// handles cheaply). When the bytes come slowly (less than [_listStep]
  /// per [_listSlowStep]) the complete elements are read while the rest
  /// arrives, so the work left after the last byte is about one step.
  /// Bytes go into one buffer of that size, as in [readAll].
  ///
  /// The values and errors are those of [readJson] and the list's `item`:
  /// a body the fast path does not take is decoded whole by the SDK, and
  /// the elements not yet turned into models are taken from that. One
  /// difference only shows in `item`'s side effects: on a body that turns
  /// out to be broken further on, `item` has already run for the elements
  /// before the break (the call still fails with the decoding error).
  Future<_JsonBody> _readList(
    TransportResponse response,
    _ListOf<Object?> list,
    JsonElementReader reader,
    int total,
    int cap,
    Progress? onReceive,
  ) {
    final buffer = Uint8List(total);
    var received = 0;
    var seen = 0;
    var stepStarted = _Timeouts.now;
    BytesBuilder? overflow;
    return _read(
      response.body,
      (chunk) {
        final end = received + chunk.length;
        if (overflow == null && end <= total) {
          buffer.setRange(received, end, chunk);
          if (end - seen >= _listStep) {
            final now = _Timeouts.now;
            if (now - stepStarted >= _listSlowStep) {
              reader.read(Uint8List.sublistView(buffer, 0, end));
            }
            stepStarted = now;
            seen = end;
          }
        } else {
          // More than the header said: keep going without the buffer.
          if (end > cap) throw _tooLarge(cap);
          (overflow ??= BytesBuilder(
            copy: false,
          )..add(Uint8List.sublistView(buffer, 0, received))).add(chunk);
        }
        received = end;
        onReceive?.call(received, total);
      },
      () {
        final more = overflow;
        return list.finish(
          request,
          url,
          reader,
          more != null
              ? more.takeBytes()
              : received == total
              ? buffer
              : Uint8List.sublistView(buffer, 0, received),
        );
      },
    );
  }

  /// Bodies from this size up that arrive fast are decoded on several
  /// cores (more CPU in all, less wall time); smaller ones in one pass.
  static const _parallelFrom = 8 * 1024 * 1024;

  /// How many bytes [_readList] collects before reading elements.
  static const _listStep = 64 * 1024;

  /// Microseconds: a [_listStep] that took longer came over a slow link.
  static const _listSlowStep = 500;

  /// How many bytes [readJson] collects before decoding them.
  static const _decodeStep = 256 * 1024;

  /// Microseconds: a step that took longer to arrive came over a slow link.
  static const _slowStep = 2000;

  /// Bodies up to this size (by `content-length`) get one buffer up front;
  /// never more than the call's limit, as a larger length fails first.
  static const _maxPreallocated = 256 * 1024 * 1024;

  /// A byte count no body reaches: the limit when there is none. 2^52
  /// written out: on the web `1 << 52` is 0 (shifts work on 32 bits), which
  /// failed every body.
  static const _unlimited = 0x10000000000000;

  Stream<List<int>> streamBody(TransportResponse response) {
    final total = response.contentLength;
    // Only a per-call limit applies to a stream (big downloads).
    final cap = request.maxResponseBytes ?? _unlimited;
    var received = 0;
    late final StreamController<List<int>> out;
    StreamSubscription<List<int>>? source;
    out = StreamController<List<int>>(
      onListen: () {
        source = response.body.listen(
          (chunk) {
            received += chunk.length;
            if (received > cap) {
              if (out.isClosed) return;
              source?.cancel();
              out.addError(_tooLarge(cap));
              end();
              out.close();
              return;
            }
            request.onReceive?.call(received, total);
            out.add(chunk);
          },
          onError: (Object e, StackTrace s) {
            if (out.isClosed) return;
            out.addError(
              _reason ??
                  (e is NetError
                      ? e
                      : NetUnexpected(request.method, url, e, s)),
              s,
            );
          },
          onDone: () {
            end();
            out.close();
          },
        );
        _stop.future.then((reason) {
          if (out.isClosed) return;
          source?.cancel();
          out.addError(reason);
          out.close();
        });
      },
      onPause: () => source?.pause(),
      onResume: () => source?.resume(),
      onCancel: () {
        end();
        return source?.cancel();
      },
    );
    return out.stream;
  }

  void end() {
    if (_ended) return;
    _ended = true;
    net._timeouts.remove(this);
    _removeRunListener?.call();
    _removeTokenListener?.call();
  }

  (Map<String, String>, Stream<List<int>>?, int?) _encode() {
    final files = request.files;
    if (files != null) return _multipart(files, request.form ?? const {});
    final List<int>? bytes;
    final Map<String, String> headers;
    if (request.json != null) {
      bytes = utf8.encode(jsonEncode(request.json));
      headers = {'content-type': 'application/json; charset=utf-8'};
    } else if (request.form != null) {
      bytes = utf8.encode(Uri(queryParameters: request.form).query);
      headers = {
        'content-type': 'application/x-www-form-urlencoded; charset=utf-8',
      };
    } else if (request.bytes != null) {
      bytes = request.bytes;
      headers = {'content-type': 'application/octet-stream'};
    } else {
      return (const {}, null, null);
    }
    return (
      headers,
      _progress(Stream.value(bytes!), bytes.length),
      bytes.length,
    );
  }

  (Map<String, String>, Stream<List<int>>, int) _multipart(
    List<FormFile> files,
    Map<String, String> fields,
  ) {
    // Unguessable, so file content cannot forge a part boundary.
    final random = Random.secure();
    final boundary =
        'lucia-${List.generate(24, (_) => random.nextInt(36).toRadixString(36)).join()}';
    String quoted(String v) => v
        .replaceAll('\r\n', '%0D%0A')
        .replaceAll('\n', '%0A')
        .replaceAll('"', '%22');
    final parts = <(List<int>, Stream<List<int>> Function()?, int)>[];
    for (final MapEntry(:key, :value) in fields.entries) {
      parts.add((
        utf8.encode(
          '--$boundary\r\ncontent-disposition: form-data; '
          'name="${quoted(key)}"\r\n\r\n$value\r\n',
        ),
        null,
        0,
      ));
    }
    for (final file in files) {
      parts.add((
        utf8.encode(
          '--$boundary\r\ncontent-disposition: form-data; '
          'name="${quoted(file.field)}"; filename="${quoted(file.filename)}"'
          '\r\ncontent-type: ${file.contentType}\r\n\r\n',
        ),
        file._open,
        file.length,
      ));
    }
    final end = utf8.encode('--$boundary--\r\n');
    var length = end.length;
    for (final (head, stream, size) in parts) {
      length += head.length + size + (stream == null ? 0 : 2);
    }
    Stream<List<int>> body() async* {
      for (final (head, stream, _) in parts) {
        yield head;
        if (stream != null) {
          yield* stream();
          yield const [13, 10];
        }
      }
      yield end;
    }

    return (
      {'content-type': 'multipart/form-data; boundary=$boundary'},
      _progress(body(), length),
      length,
    );
  }

  Stream<List<int>> _progress(Stream<List<int>> body, int total) {
    final onSend = request.onSend;
    if (onSend == null) return body;
    return ProgressBody(body, total, onSend);
  }
}

/// A decoded JSON body, or why it could not be decoded.
final class _JsonBody {
  _JsonBody(
    this.request,
    this.url,
    this.json,
    this.error,
    this.stackTrace, {
    this.mapped = false,
  });

  final NetRequest request;
  final Uri url;
  final Object? json;

  /// Whether [json] is already the list of models (see [_ListOf]).
  final bool mapped;
  final Object? error;
  final StackTrace? stackTrace;
}

/// Turns the elements of a JSON list into models with `item` as a
/// [JsonElementReader] hands them over (see `_Call._readList`). The first
/// error `item` throws is kept and returned at the end, as the call's
/// `NetDecodeError`, unless the body itself turns out not to be valid JSON
/// (that error wins, as it does when the whole body is decoded first).
final class _ListOf<T> {
  _ListOf(this._item);

  final T Function(Map<String, dynamic> json) _item;
  final List<T> _out = <T>[];
  Object? _error;
  StackTrace? _stackTrace;

  void add(Object? element) {
    if (_error != null) return;
    try {
      _out.add(_item(Net._object(element)));
    } catch (error, stackTrace) {
      _error = error;
      _stackTrace = stackTrace;
    }
  }

  /// The result once the whole body [bytes] is in.
  _JsonBody finish(
    NetRequest request,
    Uri url,
    JsonElementReader reader,
    Uint8List bytes,
  ) {
    if (!reader.finish(bytes)) {
      // Not for the fast path: the SDK decides (its value or its error).
      final Object? json;
      try {
        json = bytes.isEmpty ? null : decodeUtf8Json(bytes);
      } catch (error, stackTrace) {
        return _JsonBody(request, url, null, error, stackTrace);
      }
      // Nothing turned into a model yet: the usual conversion does it all.
      if (reader.count == 0) return _JsonBody(request, url, json, null, null);
      // An array: the elements from where the fast path stopped.
      final rest = json! as List;
      for (var i = reader.count; i < rest.length; i++) {
        add(rest[i]);
      }
    }
    final error = _error;
    if (error != null) {
      return _JsonBody(request, url, null, error, _stackTrace);
    }
    return _JsonBody(request, url, _out, null, null, mapped: true);
  }
}

/// Takes the one value a chunked JSON decoder produces.
final class _ValueSink implements Sink<Object?> {
  Object? value;

  @override
  void add(Object? data) => value = data;

  @override
  void close() {}
}
