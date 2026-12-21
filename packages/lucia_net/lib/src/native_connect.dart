// How the HTTP engine opens a plain `http` connection on the native engine
// (wire_native.dart). Internal. The web build gets native_connect_stub.dart.
import 'dart:async';
import 'dart:io';

import 'native_poller.dart';
import 'wire_io.dart';
import 'wire_native.dart';

/// Opens a native connection to [url]'s host and port, with the same
/// timeout, abort and errors as the `dart:io` path: [onAbort] gets the
/// function that stops it. Null at once where the native engine cannot run
/// here; the future gives null when it cannot make this connection. The
/// socket has TCP_NODELAY set.
Future<WireBase?>? connectNative(
  Uri url,
  void Function(void Function() abort) onAbort,
  Duration? timeout,
) {
  final poller = NativePoller.instance;
  if (poller == null) return null;
  return _connect(poller, url, onAbort, timeout);
}

Future<WireBase?> _connect(
  NativePoller poller,
  Uri url,
  void Function(void Function() abort) onAbort,
  Duration? timeout,
) async {
  final attempt = NativeConnect(poller, url.host, url.port);
  onAbort(attempt.cancel);
  try {
    return timeout == null
        ? await attempt.future
        : await attempt.future.timeout(
            timeout,
            onTimeout: () {
              attempt.cancel();
              throw SocketException(
                'Connection timed out after ${timeout.inMilliseconds} ms',
                address: InternetAddress.tryParse(url.host),
                port: url.port,
              );
            },
          );
  } catch (_) {
    attempt.cancel();
    rethrow;
  }
}
