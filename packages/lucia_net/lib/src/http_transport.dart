import 'dart:async';

import 'client_io.dart' if (dart.library.js_interop) 'client_web.dart';
import 'engine_options.dart';
import 'transport.dart';

/// The default transport (FR-52): Lucia's own HTTP client, with no package
/// dependencies.
///
/// - Android, iOS, desktop and server: Lucia's own HTTP/1.1 client on
///   `dart:io` sockets (plain `http` can opt in to a native socket on
///   macOS, iOS, Android and Linux, see [useNativeSockets]), TLS
///   always through `dart:io` `SecureSocket`. Connections are kept
///   alive and reused per host; request bodies stream to the socket,
///   responses stream back (chunked or fixed length, as views of what the
///   socket read, without copies), redirects are followed (GET and HEAD,
///   and POST after a 303; credentials are not sent to another host), gzip
///   is decoded, and a cancel or timeout closes the socket. When
///   `HttpOverrides` are set (Flutter widget tests, a debugging proxy or
///   certificate override) it runs on `HttpClient` instead, so they apply.
/// - Web: the browser's `fetch` (streamed responses, `AbortController` to
///   cancel), and `XMLHttpRequest` when the call reports upload progress,
///   so the progress follows the bytes that really went out.
///
/// On mobile, desktop and server, `httpTransportWith` in
/// `package:lucia_net/io.dart` runs it on an `HttpClient` you configured
/// (proxy, certificates, user agent).
final class HttpTransport implements Transport {
  /// Creates the platform's client.
  ///
  /// [connectTimeout] limits how long opening a connection may take (not on
  /// web, where the browser decides). [withCredentials] sends cookies and
  /// HTTP auth on cross-origin requests (web only; elsewhere cookies are
  /// headers you set). [allowHttpsToHttpRedirect] lets a redirect go from
  /// `https` to plain `http` (off by default: such a redirect fails, so a
  /// call made over TLS never continues in the clear; on web the browser
  /// decides).
  HttpTransport({
    Duration? connectTimeout,
    bool withCredentials = false,
    bool allowHttpsToHttpRedirect = false,
  }) : _client = PlatformClient(
         connectTimeout: connectTimeout,
         withCredentials: withCredentials,
         allowHttpsToHttpRedirect: allowHttpsToHttpRedirect,
       );

  HttpTransport._(this._client);

  /// Whether plain `http://` connections use Lucia's native socket engine
  /// on macOS, iOS, Android and Linux (false by default: opt in).
  ///
  /// The native engine is a non-blocking socket driven through `dart:ffi`.
  /// It spends less CPU per request than a `dart:io` socket, and a cancel
  /// or timeout shuts the socket down on the calling thread (a `dart:io`
  /// close is a message to the I/O thread). Everything else behaves the
  /// same. Where it cannot be used (a link-local IPv6 or Unix address),
  /// the connection uses `dart:io` on its own. Set this to true to use
  /// the native engine where it runs (it is not the default: on the
  /// 5 MiB download benchmark it is slower than the `dart:io` engine);
  /// it is read each time a connection opens. It has no effect on
  /// `https://` (always `dart:io` TLS), on Windows or on the web.
  static bool get useNativeSockets => nativeSocketsEnabled;
  static set useNativeSockets(bool value) {
    nativeSocketsEnabled = value;
    setNativeSockets(value);
  }

  final PlatformClient _client;

  @override
  Future<TransportResponse> send(TransportRequest request) =>
      _client.send(request);

  @override
  void close() => _client.close();
}

/// An [HttpTransport] on [client], a `dart:io` `HttpClient` (used by
/// `httpTransportWith` in `package:lucia_net/io.dart`). Internal.
HttpTransport httpTransportOn(
  Object client, {
  bool allowHttpsToHttpRedirect = false,
}) => HttpTransport._(
  PlatformClient.wrap(
    client,
    allowHttpsToHttpRedirect: allowHttpsToHttpRedirect,
  ),
);

/// An [HttpTransport] on [client] (internal, for tests).
HttpTransport httpTransportOnPlatform(PlatformClient client) =>
    HttpTransport._(client);
