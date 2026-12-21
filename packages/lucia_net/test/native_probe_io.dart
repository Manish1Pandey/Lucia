import 'package:lucia_net/src/native_poller.dart';
import 'package:lucia_net/src/native_posix.dart';

/// Sockets the native engine has open now, or null when it never started.
int? nativeLiveCount() => NativePoller.existing?.liveCount;

/// Open fds of this process: every fd below 65536 that `fcntl(F_GETFL)`
/// accepts. (Listing /dev/fd stats each entry, which fails for the
/// listing's own fd, closed by then.)
int openFdCount() {
  var count = 0;
  for (var fd = 0; fd < 65536; fd++) {
    if (sysFcntl(fd, Posix.fGetfl, 0) != -1) count++;
  }
  return count;
}
