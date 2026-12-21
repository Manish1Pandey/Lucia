import 'dart:io';

import 'package:lucia_net/src/client_io.dart';
import 'package:lucia_net/src/http_transport.dart';

export 'package:lucia_net/src/client_io.dart' show PlatformClient;

/// An [HttpTransport] on Lucia's own HTTP engine with TLS [context].
HttpTransport engineTransport({SecurityContext? context}) =>
    httpTransportOnPlatform(PlatformClient(context: context));
