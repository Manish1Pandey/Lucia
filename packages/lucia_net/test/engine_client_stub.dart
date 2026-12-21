// The web stand-ins for engine_client_io.dart (see engine_client_shim.dart).
import 'dart:io';

import 'package:lucia_net/src/http_transport.dart';

final class PlatformClient {
  PlatformClient() {
    throw UnsupportedError('the HTTP engine is VM-only');
  }

  bool get usesEngine => false;
}

HttpTransport engineTransport({SecurityContext? context}) =>
    throw UnsupportedError('the HTTP engine is VM-only');
