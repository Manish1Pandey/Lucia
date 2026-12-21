/// The DevTools extension host protocol: the `postMessage` events DevTools
/// and an extension iframe exchange, and the URI rules DevTools applies.
///
/// The message formats match the ones Dart DevTools speaks, so DevTools
/// treats this panel like any other extension. Pure Dart: no browser APIs,
/// so it is tested on the VM.
library;

/// Events sent over `postMessage` between DevTools and the extension.
enum HostEventType {
  /// DevTools asks whether the extension is ready; answered with [pong].
  ping(HostEventDirection.toExtension),

  /// The answer to [ping].
  pong(HostEventDirection.toDevTools),

  /// DevTools asks the extension to reload itself.
  forceReload(HostEventDirection.toExtension),

  /// DevTools announces the VM service URI of the connected app (or `null`
  /// when the app went away). The extension sends it without data to ask
  /// for the URI.
  vmServiceConnection(HostEventDirection.bidirectional),

  /// DevTools switched between its light and dark theme.
  themeUpdate(HostEventDirection.toExtension),

  /// Asks DevTools to show a short notification.
  showNotification(HostEventDirection.toDevTools),

  /// Asks DevTools to show a banner on the extension's screen.
  showBannerMessage(HostEventDirection.toDevTools),

  /// Asks DevTools to copy text to the clipboard (works inside IDEs too).
  copyToClipboard(HostEventDirection.toDevTools),

  /// Any event type this extension does not know.
  unknown(HostEventDirection.bidirectional);

  const HostEventType(this._direction);

  final HostEventDirection _direction;

  /// The type named [name], or [unknown].
  static HostEventType from(String name) {
    for (final type in values) {
      if (type.name == name) return type;
    }
    return unknown;
  }

  /// Whether this event may travel in [direction].
  bool supports(HostEventDirection direction) =>
      _direction == direction || _direction == HostEventDirection.bidirectional;
}

/// Which way an event may travel.
enum HostEventDirection { bidirectional, toDevTools, toExtension }

/// Parameter names and values DevTools uses in events and query strings.
abstract final class HostParams {
  static const theme = 'theme';
  static const themeLight = 'light';
  static const themeDark = 'dark';
  static const uri = 'uri';
  static const dtdUri = 'dtdUri';
  static const backgroundColor = 'backgroundColor';
  static const foregroundColor = 'foregroundColor';
  static const embedMode = 'embedMode';

  /// The `source` every message this extension posts carries. DevTools'
  /// own extension framework uses this value; messages that come back with
  /// it are the extension's own and are ignored.
  static const source = 'ExtensionManager';
}

/// DevTools uses the dark theme unless told otherwise.
const bool darkThemeByDefault = true;

/// One message: `{type, data?, source?}`.
final class HostEvent {
  const HostEvent(this.type, {this.data, this.source});

  /// Parses a message, or returns null when it is not a host event.
  static HostEvent? tryParse(Object? message) {
    if (message is! Map) return null;
    final type = message[_typeKey];
    if (type is! String) return null;
    final rawData = message[_dataKey];
    final Map<String, Object?>? data;
    if (rawData == null) {
      data = null;
    } else if (rawData is Map) {
      data = {for (final e in rawData.entries) '${e.key}': e.value as Object?};
    } else {
      return null;
    }
    final source = message[_sourceKey];
    return HostEvent(
      HostEventType.from(type),
      data: data,
      source: source is String ? source : null,
    );
  }

  static const _typeKey = 'type';
  static const _dataKey = 'data';
  static const _sourceKey = 'source';

  final HostEventType type;
  final Map<String, Object?>? data;
  final String? source;

  /// The message as posted to DevTools, `source` included.
  Map<String, Object?> toMessage() => {
    _typeKey: type.name,
    _dataKey: ?data,
    _sourceKey: HostParams.source,
  };

  @override
  String toString() => 'HostEvent(${type.name}, $data, $source)';

  /// Asks DevTools for the connected app's VM service URI.
  static const requestVmService = HostEvent(HostEventType.vmServiceConnection);

  /// The answer to a ping.
  static const pong = HostEvent(HostEventType.pong);

  /// A notification DevTools shows for a few seconds.
  factory HostEvent.notification(String message) =>
      HostEvent(HostEventType.showNotification, data: {'message': message});

  /// A banner DevTools shows on this extension's screen until dismissed.
  /// [type] is `warning` or `error`; [extensionName] must be the `name` in
  /// `config.yaml`.
  factory HostEvent.banner({
    required String id,
    required String type,
    required String message,
    required String extensionName,
    bool ignoreIfAlreadyDismissed = true,
    bool dismissOnConnectionChanges = true,
  }) {
    if (type != 'warning' && type != 'error') {
      throw ArgumentError.value(type, 'type', "must be 'warning' or 'error'");
    }
    return HostEvent(
      HostEventType.showBannerMessage,
      data: {
        'id': id,
        'bannerMessageType': type,
        'message': message,
        'extensionName': extensionName,
        'ignoreIfAlreadyDismissed': ignoreIfAlreadyDismissed,
        'dismissOnConnectionChanges': dismissOnConnectionChanges,
      },
    );
  }

  /// Asks DevTools to copy [content]; DevTools then shows [successMessage].
  factory HostEvent.copy(
    String content, {
    String successMessage = 'Copied to clipboard',
  }) => HostEvent(
    HostEventType.copyToClipboard,
    data: {'content': content, 'successMessage': successMessage},
  );
}

final _ipv4Loopback = RegExp(
  r'^127(?:\.(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)){3}$',
);

/// Whether [host] is this machine (`localhost`, `::1`, `127.x.x.x`).
bool isLoopbackHost(String host) {
  final h = host.toLowerCase();
  return h == 'localhost' || h == '::1' || _ipv4Loopback.hasMatch(h);
}

Uri? _canonicalHttpOrigin(String origin) {
  if (origin.isEmpty || origin == 'null') return null;
  final uri = Uri.tryParse(origin);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  try {
    if (uri.origin != origin) return null;
  } on StateError {
    return null;
  }
  return uri;
}

/// Whether a message from [origin] may come from DevTools: the extension's
/// own origin, or both on loopback (DevTools and the extension served from
/// different local ports).
bool isAllowedDevToolsOrigin(String origin, {required String windowOrigin}) {
  final originUri = _canonicalHttpOrigin(origin);
  if (originUri == null) return false;
  if (origin == windowOrigin) return true;
  final windowUri = _canonicalHttpOrigin(windowOrigin);
  if (windowUri == null) return false;
  return isLoopbackHost(windowUri.host) && isLoopbackHost(originUri.host);
}

const _vmServiceSchemes = {'http', 'https', 'ws', 'wss', 'sse', 'sses'};

/// Cleans a VM service URI the way DevTools does: strips a DevTools
/// `?uri=` prefix, decodes a copied encoded URI, drops the fragment. Only
/// loopback hosts are accepted. Null when the value is not usable.
Uri? normalizeVmServiceUri(String value) {
  var text = value.trim();
  const token = '?uri=';
  final at = text.indexOf(token);
  if (at >= 0) text = text.substring(at + token.length);
  if (text.contains('%3A%2F%2F')) {
    try {
      text = Uri.decodeFull(text);
    } on ArgumentError {
      return null;
    }
  }
  final uri = Uri.tryParse(text.trim())?.removeFragment();
  if (uri == null || !uri.isAbsolute) return null;
  if (!_vmServiceSchemes.contains(uri.scheme) || !isLoopbackHost(uri.host)) {
    return null;
  }
  return uri;
}

/// The WebSocket URI for a VM service URI: `http` → `ws`, `https` → `wss`,
/// `/ws` appended to the path unless present.
Uri webSocketUri(Uri serviceUri) {
  final secure = serviceUri.isScheme('wss') || serviceUri.isScheme('https');
  final path = serviceUri.path;
  return serviceUri.replace(
    scheme: secure ? 'wss' : 'ws',
    path: path.endsWith('/ws')
        ? path
        : path.endsWith('/')
        ? '${path}ws'
        : '$path/ws',
  );
}

/// Whether [uri] is served over Server-Sent Events (Dart web apps run
/// through DWDS).
bool isSseUri(Uri uri) => uri.scheme == 'sse' || uri.scheme == 'sses';

/// The HTTP URL an SSE VM service URI is reached at.
Uri sseHttpUri(Uri uri) =>
    uri.replace(scheme: uri.scheme == 'sse' ? 'http' : 'https');

/// Whether a theme value means dark, as DevTools decides it: `dark` is
/// dark, any other value is light, and no value is the default (dark).
bool isDarkTheme(String? value) =>
    value == null ? darkThemeByDefault : value == HostParams.themeDark;

/// [uri] with the query parameter [key] set to [value], or removed when [value] is null.
Uri withQueryParameter(Uri uri, String key, String? value) {
  final params = Map.of(uri.queryParameters);
  if (value == null) {
    params.remove(key);
  } else {
    params[key] = value;
  }
  return uri.replace(queryParameters: params);
}
