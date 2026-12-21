// io_storage_test.dart is VM-only, but `flutter test --platform chrome`
// compiles every test file of the package into one web bundle, and
// app_folder_io.dart imports dart:ffi (not available on the web). This
// shim keeps that import out of the web build; the stub is never run.
export 'package:lucia/src/storage/app_folder_io.dart'
    if (dart.library.js_interop) 'app_folder_stub.dart';
