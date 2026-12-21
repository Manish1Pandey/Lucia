/// Browser transports to the VM service, over `dart:js_interop`: a
/// WebSocket (Flutter and Dart VM apps) and SSE (Dart web apps served by
/// DWDS, `sse:`/`sses:` URIs).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math';

import '../host/protocol.dart';
import 'rpc.dart';

/// Opens the right transport for a VM service [uri].
Future<RpcTransport> openTransport(Uri uri) =>
    isSseUri(uri) ? _SseTransport.open(sseHttpUri(uri)) : _WebSocketTransport.open(webSocketUri(uri));

@JS('WebSocket')
extension type _WebSocket._(JSObject _) implements JSObject {
  external factory _WebSocket(String url);
  external void send(String data);
  external void close();
  external set onopen(JSFunction? handler);
  external set onmessage(JSFunction? handler);
  external set onerror(JSFunction? handler);
  external set onclose(JSFunction? handler);
}

extension type _MessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
}

extension type _CloseEvent._(JSObject _) implements JSObject {
  external int get code;
  external String get reason;
}

final class _WebSocketTransport implements RpcTransport {
  _WebSocketTransport._(this._socket);

  static Future<RpcTransport> open(Uri uri) {
    final opened = Completer<RpcTransport>();
    final _WebSocket socket;
    try {
      socket = _WebSocket(uri.toString());
    } catch (error) {
      return Future.error(StateError('Cannot open $uri: $error'));
    }
    final transport = _WebSocketTransport._(socket);
    socket
      ..onopen = ((JSAny? _) {
        if (!opened.isCompleted) opened.complete(transport);
      }).toJS
      ..onmessage = ((_MessageEvent event) {
        final data = event.data;
        if (data.isA<JSString>()) {
          transport._messages.add((data! as JSString).toDart);
        }
      }).toJS
      ..onerror = ((JSAny? _) {
        if (!opened.isCompleted) {
          opened.completeError(StateError('Cannot connect to $uri'));
        }
      }).toJS
      ..onclose = ((_CloseEvent event) {
        if (!opened.isCompleted) {
          opened.completeError(
            StateError('Cannot connect to $uri (closed with ${event.code})'),
          );
        }
        transport._finish();
      }).toJS;
    return opened.future;
  }

  final _WebSocket _socket;
  final _messages = StreamController<String>();
  final _done = Completer<void>();

  void _finish() {
    if (_done.isCompleted) return;
    _socket
      ..onopen = null
      ..onmessage = null
      ..onerror = null
      ..onclose = null;
    _done.complete();
    unawaited(_messages.close());
  }

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  void send(String message) {
    if (_done.isCompleted) throw StateError('The connection is closed.');
    _socket.send(message);
  }

  @override
  Future<void> close() async {
    if (_done.isCompleted) return;
    _socket.close();
    _finish();
  }
}

@JS('EventSource')
extension type _EventSource._(JSObject _) implements JSObject {
  external factory _EventSource(String url, JSObject init);
  external void close();
  external void addEventListener(String type, JSFunction listener);
  external set onopen(JSFunction? handler);
  external set onerror(JSFunction? handler);
}

@JS('fetch')
external JSPromise<JSAny?> _fetch(String url, JSObject init);

/// The bidirectional SSE protocol of DWDS: events arrive on an
/// `EventSource` at `<url>?sseClientId=<id>` as JSON-encoded strings;
/// messages go out as POSTs to `...&messageId=<n>`, in order.
final class _SseTransport implements RpcTransport {
  _SseTransport._(this._url, this._source);

  static Future<RpcTransport> open(Uri uri) {
    final opened = Completer<RpcTransport>();
    final url = '$uri?sseClientId=DevToolsService-${_clientId()}';
    final source = _EventSource(url, {'withCredentials': true}.jsify()! as JSObject);
    final transport = _SseTransport._(url, source);
    source
      ..onopen = ((JSAny? _) {
        transport._errorTimer?.cancel();
        if (!opened.isCompleted) opened.complete(transport);
      }).toJS
      ..onerror = ((JSAny? _) {
        // EventSource retries by itself: give it 5 s before giving up.
        if (transport._errorTimer?.isActive ?? false) return;
        transport._errorTimer = Timer(const Duration(seconds: 5), () {
          if (!opened.isCompleted) {
            opened.completeError(StateError('Cannot connect to $uri'));
          }
          unawaited(transport.close());
        });
      }).toJS
      ..addEventListener(
        'message',
        ((_MessageEvent event) {
          final data = event.data;
          if (!data.isA<JSString>()) return;
          final decoded = jsonDecode((data! as JSString).toDart);
          if (decoded is String) transport._messages.add(decoded);
        }).toJS,
      )
      ..addEventListener(
        'control',
        ((_MessageEvent event) {
          if (event.data.dartify() == 'close') unawaited(transport.close());
        }).toJS,
      );
    return opened.future;
  }

  static String _clientId() {
    final random = Random.secure();
    return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  final String _url;
  final _EventSource _source;
  final _messages = StreamController<String>();
  final _done = Completer<void>();
  Timer? _errorTimer;
  int _lastMessageId = -1;
  Future<void> _sending = Future.value();

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  void send(String message) {
    if (_done.isCompleted) throw StateError('The connection is closed.');
    final url = '$_url&messageId=${++_lastMessageId}';
    final init = {
      'method': 'POST',
      'body': jsonEncode(message),
      'credentials': 'include',
    }.jsify()! as JSObject;
    _sending = _sending.then((_) async {
      try {
        await _fetch(url, init).toDart;
      } catch (_) {
        await close();
      }
    });
  }

  @override
  Future<void> close() async {
    if (_done.isCompleted) return;
    _errorTimer?.cancel();
    _source.close();
    _done.complete();
    await _messages.close();
  }
}
