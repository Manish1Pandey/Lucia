/// Opens a transport to a VM service URI on the current platform: the
/// browser's WebSocket / EventSource on the web, `dart:io` elsewhere.
library;

export 'transport_io.dart' if (dart.library.js_interop) 'transport_web.dart';
