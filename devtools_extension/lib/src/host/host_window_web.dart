/// The browser window, through `dart:js_interop`.
library;

import 'dart:async';
import 'dart:js_interop';

import 'host.dart';

/// The window the panel runs in.
HostWindow createHostWindow() => _BrowserWindow();

@JS('window')
external _Window get _window;

extension type _Window._(JSObject _) implements JSObject {
  external _Location get location;
  external _History get history;
  external String get origin;
  external JSObject? get parent;
  external void postMessage(JSAny? message, String targetOrigin);
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
}

extension type _Location._(JSObject _) implements JSObject {
  external String get href;
  external void reload();
}

extension type _History._(JSObject _) implements JSObject {
  external JSAny? get state;
  external void replaceState(JSAny? state, String unused, String url);
}

extension type _MessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
  external String get origin;
  external JSAny? get source;
}

final class _BrowserWindow implements HostWindow {
  late final StreamController<WindowMessage> _messages =
      StreamController<WindowMessage>.broadcast(
        onListen: () => _window.addEventListener('message', _listener),
        onCancel: () => _window.removeEventListener('message', _listener),
      );

  late final JSFunction _listener = ((_MessageEvent event) {
    final parent = _window.parent;
    final source = event.source;
    _messages.add(
      WindowMessage(
        data: event.data.dartify(),
        origin: event.origin,
        fromParent:
            parent != null && source != null && source.strictEquals(parent).toDart,
      ),
    );
  }).toJS;

  @override
  Uri get location => Uri.parse(_window.location.href);

  @override
  String get origin => _window.origin;

  @override
  Stream<WindowMessage> get messages => _messages.stream;

  @override
  void postToParent(Map<String, Object?> message, String targetOrigin) =>
      (_window.parent as _Window?)?.postMessage(message.jsify(), targetOrigin);

  @override
  void replaceLocation(Uri uri) {
    final history = _window.history;
    history.replaceState(history.state, '', uri.toString());
  }

  @override
  void reload() => _window.location.reload();
}
