// engine_io_test.dart is VM-only, but `flutter test --platform chrome`
// compiles every test file of the package into one web bundle. There
// http_transport.dart uses client_web.dart's PlatformClient, so naming
// client_io.dart's PlatformClient directly does not compile. This shim
// gives the VM classes on the VM and never-run stand-ins on the web.
export 'engine_client_io.dart'
    if (dart.library.js_interop) 'engine_client_stub.dart';
