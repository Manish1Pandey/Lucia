/// gRPC for Lucia (FR-GRPC-01..22): methods, channels, call options,
/// errors, interceptors and the transport contract. Platform-neutral: no
/// `dart:io`. For the HTTP/2 channel on mobile, desktop and server import
/// `package:lucia_grpc/io.dart`.
///
/// ```dart
/// static final _sayHello = Method<HelloRequest, HelloReply>.proto(
///   '/helloworld.Greeter/SayHello',
///   HelloReply.fromBuffer,
/// );
/// final reply = await channel.unary(_sayHello, HelloRequest()..name = 'Ada');
/// ```
library;

export 'package:lucia/lucia.dart' show RetryPolicy;
export 'package:lucia_net/lucia_net.dart' show CancelToken;

export 'src/channel.dart' show GrpcCall, GrpcChannel;
export 'src/codec.dart' show GrpcBoundedCodec, GrpcCodec;
export 'src/interceptor.dart' show GrpcInterceptor;
export 'src/method.dart' show CallOptions, Method;
export 'src/status.dart' show GrpcError, GrpcStatusDetail, StatusCode;
export 'src/transport.dart'
    show ChannelState, GrpcMessage, GrpcMessageLimit, GrpcStream, GrpcTransport;

// gRPC-Web and store glue (grpcweb)
export 'src/platform.dart' show platformChannel;
export 'src/store.dart' show GrpcCell, GrpcStreamCell;
export 'src/web/grpc_web_channel.dart' show GrpcWebChannel;
export 'src/web/grpc_web_transport.dart' show GrpcWebMode, GrpcWebTransport;
