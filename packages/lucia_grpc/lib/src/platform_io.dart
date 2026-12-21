import 'channel.dart';
import 'interceptor.dart';
import 'io/transport_io.dart';
import 'method.dart';

/// `platformChannel` on `dart:io`: HTTP/2.
GrpcChannel platformChannel(
  String host,
  int port,
  bool secure,
  Uri? webUrl,
  CallOptions options,
  List<GrpcInterceptor> interceptors,
) => Http2Channel(
  host,
  port: port,
  security: secure
      ? const ChannelSecurity.tls()
      : const ChannelSecurity.insecure(),
  options: options,
  interceptors: interceptors,
);
