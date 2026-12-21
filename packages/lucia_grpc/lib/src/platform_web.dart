import 'channel.dart';
import 'interceptor.dart';
import 'method.dart';
import 'web/grpc_web_channel.dart';

/// `platformChannel` in the browser: gRPC-Web.
GrpcChannel platformChannel(
  String host,
  int port,
  bool secure,
  Uri? webUrl,
  CallOptions options,
  List<GrpcInterceptor> interceptors,
) => GrpcWebChannel(
  webUrl ?? Uri(scheme: secure ? 'https' : 'http', host: host, port: port),
  options: options,
  interceptors: interceptors,
);
