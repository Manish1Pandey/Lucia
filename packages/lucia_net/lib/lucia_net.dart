/// Optional HTTP layer for Lucia (FR-51, FR-52): typed JSON, retry,
/// cancellation tied to store tasks, interceptors, cache, progress, all on
/// a swappable [Transport].
///
/// ```dart
/// final net = Net(baseUrl: 'https://api.shop.dev');
/// final user = await net.get('/me', as: User.fromJson);
/// ```
library;

export 'src/cache.dart' show CacheEntry, MemoryNetCache, NetCache;
export 'src/errors.dart'
    show
        NetCancelled,
        NetDecodeError,
        NetError,
        NetHttpError,
        NetOffline,
        NetTimeout,
        NetTooLarge,
        NetUnexpected;
export 'src/http_transport.dart' show HttpTransport;
export 'src/net.dart'
    show
        AuthInterceptor,
        CancelToken,
        FormFile,
        Interceptor,
        Net,
        NetRequest,
        NetResponse,
        NetStream,
        Progress;
export 'src/socket.dart' show NetSocket, NetSocketClosed, SocketState;
export 'src/transport.dart' show Transport, TransportRequest, TransportResponse;
