/// gRPC on Lucia's own HTTP/2 client, for mobile, desktop and server
/// (`dart:io`; not web): [Http2Channel], TLS or h2c, keepalive and gzip.
/// Exports everything in `package:lucia_grpc/lucia_grpc.dart` too.
///
/// ```dart
/// final channel = Http2Channel('api.shop.dev');
/// final reply = await GreeterClient(channel).sayHello(request);
/// ```
library;

export 'lucia_grpc.dart';
export 'src/io/transport_io.dart'
    show
        ChannelSecurity,
        ConnectionOptions,
        GzipCodec,
        Http2Channel,
        Http2Transport,
        KeepAlive;
