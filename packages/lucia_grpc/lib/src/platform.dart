import 'channel.dart';
import 'interceptor.dart';
import 'method.dart';
import 'platform_io.dart'
    if (dart.library.js_interop) 'platform_web.dart'
    as impl;

/// A channel to [host] that fits the platform (FR-GRPC-33), so one line of
/// app code serves every target: `Http2Channel` (HTTP/2, all four call
/// types) on mobile, desktop and server; `GrpcWebChannel` (gRPC-Web over
/// `fetch`) in browsers.
///
/// [secure] picks TLS (`https`) or plain h2c / `http`. In a browser the
/// calls go to [webUrl] when given (a gRPC-Web proxy such as Envoy often
/// listens elsewhere), else to `https://host:port` (`http` when not
/// [secure]). [options] and [interceptors] are as in [GrpcChannel].
///
/// ```dart
/// final channel = platformChannel(
///   'api.shop.dev',
///   webUrl: Uri.parse('https://web.shop.dev'),
/// );
/// final reply = await GreeterClient(channel).sayHello(HelloRequest());
/// ```
GrpcChannel platformChannel(
  String host, {
  int port = 443,
  bool secure = true,
  Uri? webUrl,
  CallOptions options = const CallOptions(),
  List<GrpcInterceptor> interceptors = const [],
}) => impl.platformChannel(host, port, secure, webUrl, options, interceptors);
