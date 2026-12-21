import 'package:lucia_net/lucia_net.dart' show Transport;

import '../channel.dart';
import '../interceptor.dart';
import 'grpc_web_transport.dart';

/// A [GrpcChannel] speaking gRPC-Web (FR-GRPC-30), for browsers: calls go
/// as HTTP requests to [url], a gRPC-Web endpoint (Envoy's `grpc_web`
/// filter, `grpcwebproxy`, or a server that speaks gRPC-Web itself).
///
/// The calls, options, interceptors, retries, deadlines, errors and logs
/// are those of every [GrpcChannel], so client classes and app code stay
/// the same on every platform. What browsers cannot do: client-streaming
/// and bidi calls send their requests in one body once the request stream
/// ends (see [GrpcWebTransport]).
///
/// ```dart
/// final channel = GrpcWebChannel(Uri.parse('https://api.shop.dev'));
/// final reply = await GreeterClient(channel).sayHello(HelloRequest());
/// ```
final class GrpcWebChannel extends GrpcChannel {
  /// A channel to [url]. [mode] picks binary or base64 text frames;
  /// [withCredentials] sends cookies on cross-origin calls; [http] carries
  /// the requests instead of a new `HttpTransport` (to share one, or in
  /// tests). The rest is as in [GrpcChannel].
  GrpcWebChannel(
    Uri url, {
    GrpcWebMode mode = GrpcWebMode.binary,
    bool withCredentials = false,
    Transport? http,
    super.options,
    List<GrpcInterceptor> interceptors = const [],
    super.codecs,
    super.tag,
    super.userAgent,
  }) : super(
         GrpcWebTransport(
           url,
           mode: mode,
           http: http,
           withCredentials: withCredentials,
         ),
         interceptors: interceptors,
       );
}
