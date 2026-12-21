import 'package:lucia_net/lucia_net.dart';

/// The default carrier off the web: `lucia_net`'s `HttpTransport`.
Transport defaultWebHttp({required bool withCredentials}) =>
    HttpTransport(withCredentials: withCredentials);
