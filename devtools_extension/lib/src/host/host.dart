/// The extension's side of the DevTools host protocol: receives the VM
/// service URI, theme changes, pings and reload requests from DevTools,
/// and sends notifications, banners and clipboard requests back.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'protocol.dart';

/// One `message` event the window received.
final class WindowMessage {
  const WindowMessage({
    required this.data,
    required this.origin,
    required this.fromParent,
  });

  /// The posted data, converted to Dart (maps, lists, strings, numbers).
  final Object? data;

  /// The sender's origin.
  final String origin;

  /// Whether the sender is the window that embeds this one (DevTools).
  final bool fromParent;
}

/// The browser window, as the host needs it. `host_window_web.dart`
/// implements it with `dart:js_interop`; tests use a fake.
abstract interface class HostWindow {
  /// The current URL.
  Uri get location;

  /// This window's origin, such as `http://127.0.0.1:9100`.
  String get origin;

  /// Messages posted to this window.
  Stream<WindowMessage> get messages;

  /// Posts [message] to the embedding window (DevTools).
  void postToParent(Map<String, Object?> message, String targetOrigin);

  /// Replaces the URL without reloading (`history.replaceState`).
  void replaceLocation(Uri uri);

  /// Reloads the page.
  void reload();
}

/// What DevTools asked the extension to connect to.
final class ConnectRequest {
  const ConnectRequest(this.uri);

  /// The normalized VM service URI, or null: disconnect.
  final Uri? uri;

  @override
  String toString() => 'ConnectRequest($uri)';
}

/// The extension's end of the DevTools host protocol.
final class DevToolsHost {
  DevToolsHost(this._window);

  final HostWindow _window;

  /// Whether DevTools shows its dark theme.
  final ValueNotifier<bool> dark = ValueNotifier(darkThemeByDefault);

  /// The latest connect request. A new object each time, so listeners hear
  /// a repeated URI too (DevTools re-sends it after the app restarts).
  final ValueNotifier<ConnectRequest?> connection = ValueNotifier(null);

  /// Colors an IDE embedding DevTools passes in the URL, as CSS hex.
  String? get ideBackground => _query[HostParams.backgroundColor];
  String? get ideForeground => _query[HostParams.foregroundColor];

  Map<String, String> get _query => _window.location.queryParameters;

  StreamSubscription<WindowMessage>? _subscription;
  bool _started = false;

  /// Starts listening to DevTools and asks for the VM service URI unless
  /// the URL already carries one.
  void start() {
    if (_started) return;
    _started = true;
    _subscription = _window.messages.listen(handleMessage);
    _setTheme(_query[HostParams.theme]);
    final uri = _query[HostParams.uri];
    if (uri == null) {
      post(HostEvent.requestVmService);
    } else {
      _connect(uri);
    }
  }

  /// Handles one window message: only DevTools (the parent window, from an
  /// allowed origin) is listened to.
  @visibleForTesting
  void handleMessage(WindowMessage message) {
    if (!message.fromParent) return;
    if (!isAllowedDevToolsOrigin(message.origin, windowOrigin: _window.origin)) {
      return;
    }
    final event = HostEvent.tryParse(message.data);
    if (event == null || event.source == HostParams.source) return;
    if (!event.type.supports(HostEventDirection.toExtension)) return;
    switch (event.type) {
      case HostEventType.ping:
        post(HostEvent.pong, targetOrigin: message.origin);
      case HostEventType.vmServiceConnection:
        _connect(event.data?[HostParams.uri] as String?);
      case HostEventType.themeUpdate:
        _setTheme(event.data?[HostParams.theme] as String?);
      case HostEventType.forceReload:
        _window.reload();
      default:
        break;
    }
  }

  void _connect(String? raw) {
    if (raw == null || raw == 'null') {
      _setQuery(HostParams.uri, null);
      connection.value = const ConnectRequest(null);
      return;
    }
    final uri = normalizeVmServiceUri(raw);
    if (uri == null) {
      showNotification(
        'Error: Unable to connect extension to VM service at $raw: '
        'not an absolute loopback VM service URI',
      );
      return;
    }
    connection.value = ConnectRequest(uri);
  }

  /// The connection to [uri] works: remember it in the URL, as DevTools'
  /// extensions do, so a reload reconnects.
  void connected(Uri uri) => _setQuery(HostParams.uri, uri.toString());

  /// The connection to [uri] failed.
  void connectionFailed(Uri uri, Object error) => showNotification(
    'Error: Unable to connect extension to VM service at $uri: $error',
  );

  void _setTheme(String? value) {
    final isDark = isDarkTheme(value);
    dark.value = isDark;
    _setQuery(
      HostParams.theme,
      isDark ? HostParams.themeDark : HostParams.themeLight,
    );
  }

  void _setQuery(String key, String? value) {
    final location = _window.location;
    if (location.queryParameters[key] == value) return;
    _window.replaceLocation(withQueryParameter(location, key, value));
  }

  /// Posts [event] to DevTools, to [targetOrigin] or this window's origin.
  void post(HostEvent event, {String? targetOrigin}) =>
      _window.postToParent(event.toMessage(), targetOrigin ?? _window.origin);

  /// A notification in DevTools' lower left corner, gone after seconds.
  void showNotification(String message) =>
      post(HostEvent.notification(message));

  /// A banner on this extension's DevTools screen until dismissed.
  void showBanner({
    required String key,
    required String type,
    required String message,
    bool ignoreIfAlreadyDismissed = true,
  }) => post(HostEvent.banner(
    id: key,
    type: type,
    message: message,
    extensionName: extensionName,
    ignoreIfAlreadyDismissed: ignoreIfAlreadyDismissed,
  ));

  /// Copies [content] through DevTools (works inside IDE web views).
  void copyToClipboard(String content, {String? successMessage}) => post(
    successMessage == null
        ? HostEvent.copy(content)
        : HostEvent.copy(content, successMessage: successMessage),
  );

  void dispose() {
    unawaited(_subscription?.cancel());
    dark.dispose();
    connection.dispose();
  }

  /// The `name` in `extension/devtools/config.yaml`.
  static const extensionName = 'lucia';
}
