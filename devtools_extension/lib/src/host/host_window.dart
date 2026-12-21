/// The browser window on the web; a window with no DevTools around it on
/// other platforms (the panel then reads the VM service URI from `uri=`
/// in [Uri.base], such as a `--dart-define`-free local run).
library;

export 'host_window_io.dart' if (dart.library.js_interop) 'host_window_web.dart';
