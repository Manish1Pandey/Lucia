// The native engine's live socket count for tests, on the VM; the web
// bundle (`flutter test --platform chrome` compiles every test file) gets a
// stand-in, since the native engine needs dart:ffi.
export 'native_probe_io.dart' if (dart.library.js_interop) 'native_probe_stub.dart';
