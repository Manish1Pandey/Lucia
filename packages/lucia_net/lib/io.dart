/// `dart:io` helpers for `lucia_net` (FR-51, FR-52): uploads from disk,
/// downloads to disk, and an [HttpTransport] on your own `HttpClient`.
/// Mobile, desktop and server; not web.
library;

import 'dart:io';

import 'lucia_net.dart';
import 'src/http_transport.dart' show httpTransportOn;

/// An [HttpTransport] on [client], an `HttpClient` you configured: proxy
/// (`findProxy`), certificates (`SecurityContext`, `badCertificateCallback`),
/// user agent, idle timeout. Closing the transport closes [client].
///
/// Redirects are followed by Lucia, not by [client], with the same rules
/// as the default transport: only a safe header allow-list goes to another
/// origin, and a redirect from `https` to plain `http` fails unless
/// [allowHttpsToHttpRedirect] is set.
///
/// ```dart
/// final net = Net(
///   baseUrl: 'https://api.shop.dev',
///   transport: httpTransportWith(
///     HttpClient(context: SecurityContext()..setTrustedCertificatesBytes(pem))
///       ..userAgent = 'shop/1.4',
///   ),
/// );
/// ```
HttpTransport httpTransportWith(
  HttpClient client, {
  bool allowHttpsToHttpRedirect = false,
}) =>
    httpTransportOn(client, allowHttpsToHttpRedirect: allowHttpsToHttpRedirect);

/// A [FormFile] read from [path] while it is sent.
FormFile fileFromPath(
  String field,
  String path, {
  String? filename,
  String contentType = 'application/octet-stream',
}) {
  final file = File(path);
  return FormFile.open(
    field,
    file.openRead,
    file.lengthSync(),
    filename: filename ?? file.uri.pathSegments.last,
    contentType: contentType,
  );
}

/// Downloads [path] into [file] as it arrives, without holding it in
/// memory. A failed or cancelled download leaves no partial file.
Future<File> downloadTo(
  Net net,
  String path,
  File file, {
  Map<String, Object?> query = const {},
  Map<String, String> headers = const {},
  CancelToken? cancel,
  Duration? timeout,
  Progress? onReceive,
}) async {
  final response = await net.stream(
    NetRequest(
      'GET',
      path,
      query: query,
      headers: headers,
      cancel: cancel,
      timeout: timeout,
      onReceive: onReceive,
    ),
  );
  final partial = File('${file.path}.part');
  final sink = partial.openWrite();
  try {
    await for (final chunk in response.body) {
      sink.add(chunk);
    }
    await sink.close();
  } catch (_) {
    try {
      await sink.close();
    } on Object {
      // The download error is the one to report.
    }
    if (partial.existsSync()) partial.deleteSync();
    rethrow;
  }
  return partial.renameSync(file.path);
}
