import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'socket_channel.dart';

/// Opens a WebSocket in the browser. Browsers do not let a page set
/// headers or a ping interval on a WebSocket, so [headers] and
/// [pingInterval] are ignored here (put a token in the URL or the first
/// message instead).
Future<SocketChannel> connectSocket(
  Uri url, {
  required Iterable<String>? protocols,
  required Map<String, String> headers,
  required Duration? pingInterval,
  required Duration connectTimeout,
}) {
  final list = protocols?.toList();
  final socket = list == null || list.isEmpty
      ? _WebSocket(url.toString().toJS)
      : _WebSocket.withProtocols(
          url.toString().toJS,
          [for (final p in list) p.toJS].toJS,
        );
  socket.binaryType = 'arraybuffer'.toJS;
  final channel = _WebChannel(socket);
  final opened = Completer<SocketChannel>();
  final timer = Timer(connectTimeout, () {
    if (opened.isCompleted) return;
    socket.close();
    opened.completeError(
      TimeoutException('WebSocket connect timed out', connectTimeout),
    );
  });
  socket
    ..onopen = ((JSAny? _) {
      timer.cancel();
      if (!opened.isCompleted) opened.complete(channel);
    }).toJS
    ..onerror = ((JSAny? _) {
      // The browser gives no detail; a close event follows.
      if (opened.isCompleted) {
        channel._error = true;
        return;
      }
      timer.cancel();
      opened.completeError(StateError('WebSocket connection to $url failed'));
    }).toJS
    ..onmessage = ((_MessageEvent event) {
      final data = event.data;
      if (data.isA<JSString>()) {
        channel._out.add((data! as JSString).toDart);
      } else if (data.isA<JSArrayBuffer>()) {
        channel._out.add((data! as JSArrayBuffer).toDart.asUint8List());
      }
    }).toJS
    ..onclose = ((_CloseEvent event) {
      timer.cancel();
      channel
        .._closeCode = event.code
        .._closeReason = event.reason;
      if (!opened.isCompleted) {
        opened.completeError(
          StateError('WebSocket connection to $url closed (${event.code})'),
        );
      }
      if (channel._error && !event.wasClean) {
        channel._out.addError(
          StateError('WebSocket connection to $url failed (${event.code})'),
        );
      }
      unawaited(channel._out.close());
    }).toJS;
  return opened.future;
}

final class _WebChannel implements SocketChannel {
  _WebChannel(this._socket);

  final _WebSocket _socket;
  final StreamController<Object> _out = StreamController<Object>();
  bool _error = false;
  int? _closeCode;
  String? _closeReason;

  @override
  Stream<Object> get messages => _out.stream;

  @override
  void send(Object message) {
    if (message is String) {
      _socket.send(message.toJS);
    } else if (message is List<int>) {
      final bytes = message is Uint8List
          ? message
          : Uint8List.fromList(message);
      _socket.send(bytes.toJS);
    } else {
      throw ArgumentError.value(message, 'message', 'a String or List<int>');
    }
  }

  @override
  Future<void> close(int code, String? reason) {
    // Browsers accept only 1000 or 3000-4999 from a page.
    final allowed = code == 1000 || (code >= 3000 && code <= 4999);
    if (!allowed) {
      _socket.close();
    } else if (reason == null) {
      _socket.closeWith(code);
    } else {
      _socket.closeWithReason(code, reason.toJS);
    }
    return _out.done;
  }

  @override
  int? get closeCode => _closeCode;

  @override
  String? get closeReason => _closeReason;
}

@JS('WebSocket')
extension type _WebSocket._(JSObject _) implements JSObject {
  external _WebSocket(JSString url);
  external _WebSocket.withProtocols(JSString url, JSArray<JSString> protocols);
  external set binaryType(JSString value);
  external void send(JSAny data);
  external void close();
  @JS('close')
  external void closeWith(int code);
  @JS('close')
  external void closeWithReason(int code, JSString reason);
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
  external bool get wasClean;
}
