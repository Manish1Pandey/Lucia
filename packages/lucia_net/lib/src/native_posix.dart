// The POSIX calls the native socket engine makes (wire_native.dart), bound
// with dart:ffi to the C library already in the process. Internal.
//
// Every binding is a leaf call (no Dart code runs during it, typed data can
// be passed by address) except the two blocking waits the poller isolate
// makes, [keventWait] and [epollWait].
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:typed_data';

/// The C library's `socket`.
@Native<Int Function(Int, Int, Int)>(symbol: 'socket', isLeaf: true)
external int sysSocket(int domain, int type, int protocol);

/// The C library's `connect`.
@Native<Int Function(Int, Pointer<Uint8>, Uint32)>(
  symbol: 'connect',
  isLeaf: true,
)
external int sysConnect(int fd, Pointer<Uint8> address, int length);

/// The C library's `read`.
@Native<IntPtr Function(Int, Pointer<Uint8>, Size)>(
  symbol: 'read',
  isLeaf: true,
)
external int sysRead(int fd, Pointer<Uint8> buffer, int count);

/// The C library's `send`.
@Native<IntPtr Function(Int, Pointer<Uint8>, Size, Int)>(
  symbol: 'send',
  isLeaf: true,
)
external int sysSend(int fd, Pointer<Uint8> buffer, int count, int flags);

/// The C library's `write`.
@Native<IntPtr Function(Int, Pointer<Uint8>, Size)>(
  symbol: 'write',
  isLeaf: true,
)
external int sysWrite(int fd, Pointer<Uint8> buffer, int count);

/// The C library's `shutdown`.
@Native<Int Function(Int, Int)>(symbol: 'shutdown', isLeaf: true)
external int sysShutdown(int fd, int how);

/// The C library's `close`.
@Native<Int Function(Int)>(symbol: 'close', isLeaf: true)
external int sysClose(int fd);

// fcntl and ioctl are variadic: on Apple arm64 the variadic part goes on the
// stack, so the binding must say so.
/// The C library's `fcntl`.
@Native<Int Function(Int, Int, VarArgs<(Int,)>)>(symbol: 'fcntl', isLeaf: true)
external int sysFcntl(int fd, int command, int argument);

/// The C library's `ioctl`.
@Native<Int Function(Int, UnsignedLong, VarArgs<(Pointer<Int32>,)>)>(
  symbol: 'ioctl',
  isLeaf: true,
)
external int sysIoctl(int fd, int request, Pointer<Int32> argument);

/// The C library's `setsockopt`.
@Native<Int Function(Int, Int, Int, Pointer<Uint8>, Uint32)>(
  symbol: 'setsockopt',
  isLeaf: true,
)
external int sysSetsockopt(
  int fd,
  int level,
  int name,
  Pointer<Uint8> value,
  int length,
);

/// The C library's `getsockopt`.
@Native<Int Function(Int, Int, Int, Pointer<Uint8>, Pointer<Uint32>)>(
  symbol: 'getsockopt',
  isLeaf: true,
)
external int sysGetsockopt(
  int fd,
  int level,
  int name,
  Pointer<Uint8> value,
  Pointer<Uint32> length,
);

/// The C library's `pipe`.
@Native<Int Function(Pointer<Int32>)>(symbol: 'pipe', isLeaf: true)
external int sysPipe(Pointer<Int32> fds);

/// The C library's `malloc`.
@Native<Pointer<Uint8> Function(Size)>(symbol: 'malloc', isLeaf: true)
external Pointer<Uint8> sysMalloc(int size);

/// The C library's `free`.
@Native<Void Function(Pointer<Uint8>)>(symbol: 'free', isLeaf: true)
external void sysFree(Pointer<Uint8> pointer);

/// The C library's `strerror`.
@Native<Pointer<Uint8> Function(Int)>(symbol: 'strerror', isLeaf: true)
external Pointer<Uint8> _strerror(int errno);

// errno: a different accessor on each C library.
/// The C library's `__error`.
@Native<Pointer<Int32> Function()>(symbol: '__error', isLeaf: true)
external Pointer<Int32> _errnoDarwin();

/// The C library's `__errno_location`.
@Native<Pointer<Int32> Function()>(symbol: '__errno_location', isLeaf: true)
external Pointer<Int32> _errnoGlibc();

/// The C library's `__errno`.
@Native<Pointer<Int32> Function()>(symbol: '__errno', isLeaf: true)
external Pointer<Int32> _errnoBionic();

// Darwin: kqueue.
/// The C library's `kqueue`.
@Native<Int Function()>(symbol: 'kqueue', isLeaf: true)
external int sysKqueue();

/// kevent for registration changes only (zero events, zero timeout): never
/// blocks, so a leaf call.
@Native<
  Int Function(Int, Pointer<Uint8>, Int, Pointer<Uint8>, Int, Pointer<Uint8>)
>(symbol: 'kevent', isLeaf: true)
external int sysKevent(
  int kq,
  Pointer<Uint8> changes,
  int changeCount,
  Pointer<Uint8> events,
  int eventCount,
  Pointer<Uint8> timeout,
);

/// kevent that waits: the poller isolate only.
@Native<
  Int Function(Int, Pointer<Uint8>, Int, Pointer<Uint8>, Int, Pointer<Uint8>)
>(symbol: 'kevent')
external int keventWait(
  int kq,
  Pointer<Uint8> changes,
  int changeCount,
  Pointer<Uint8> events,
  int eventCount,
  Pointer<Uint8> timeout,
);

// Linux and Android: epoll.
/// The C library's `epoll_create1`.
@Native<Int Function(Int)>(symbol: 'epoll_create1', isLeaf: true)
external int sysEpollCreate1(int flags);

/// The C library's `epoll_ctl`.
@Native<Int Function(Int, Int, Int, Pointer<Uint8>)>(
  symbol: 'epoll_ctl',
  isLeaf: true,
)
external int sysEpollCtl(int epfd, int op, int fd, Pointer<Uint8> event);

/// epoll_wait that waits: the poller isolate only.
@Native<Int Function(Int, Pointer<Uint8>, Int, Int)>(symbol: 'epoll_wait')
external int epollWait(int epfd, Pointer<Uint8> events, int max, int timeout);

/// The C library's `pipe2`.
@Native<Int Function(Pointer<Int32>, Int)>(symbol: 'pipe2', isLeaf: true)
external int sysPipe2(Pointer<Int32> fds, int flags);

/// The C library's `close`, for a [NativeFinalizer] (its `int` argument is
/// passed in the pointer's place: the first argument register or stack
/// slot on every ABI this engine runs on).
Pointer<NativeFinalizerFunction> get closeFinalizer =>
    Native.addressOf<NativeFunction<Int Function(Int)>>(sysClose).cast();

/// The per-OS numbers and layouts. Null where the native engine does not
/// run (Windows, Fuchsia, web).
final class Posix {
  const Posix._darwin()
    : darwin = true,
      afInet6 = 30,
      solSocket = 0xffff,
      soError = 0x1007,
      soNoSigpipe = 0x1022,
      msgNoSignal = 0,
      oNonblock = 0x4,
      eIntr = 4,
      eAgain = 35,
      eInProgress = 36,
      eAfNoSupport = 47,
      eProtoNoSupport = 43,
      eNoSys = 78,
      eConnRefused = 61,
      hardConnectErrors = const {61, 51, 65, 49, 13, 1, 60},
      hardWriteErrors = const {32, 54, 57},
      fionread = 0x4004667f,
      packedEpoll = false;

  const Posix._linux({required this.packedEpoll})
    : darwin = false,
      afInet6 = 10,
      solSocket = 1,
      soError = 4,
      soNoSigpipe = 0,
      msgNoSignal = 0x4000,
      oNonblock = 0x800,
      eIntr = 4,
      eAgain = 11,
      eInProgress = 115,
      eAfNoSupport = 97,
      eProtoNoSupport = 93,
      eNoSys = 38,
      eConnRefused = 111,
      hardConnectErrors = const {111, 101, 113, 99, 13, 1, 110},
      hardWriteErrors = const {32, 104, 107},
      fionread = 0x541B;

  /// Darwin (macOS, iOS): kqueue, sin_len, SO_NOSIGPIPE.
  final bool darwin;

  /// AF_INET6.
  final int afInet6;

  /// SOL_SOCKET.
  final int solSocket;

  /// SO_ERROR.
  final int soError;

  /// SO_NOSIGPIPE (Darwin; 0 elsewhere).
  final int soNoSigpipe;

  /// MSG_NOSIGNAL (Linux, Android; 0 on Darwin).
  final int msgNoSignal;

  /// O_NONBLOCK.
  final int oNonblock;

  /// EINTR.
  final int eIntr;

  /// EAGAIN (= EWOULDBLOCK).
  final int eAgain;

  /// EINPROGRESS.
  final int eInProgress;

  /// EAFNOSUPPORT.
  final int eAfNoSupport;

  /// EPROTONOSUPPORT.
  final int eProtoNoSupport;

  /// ENOSYS.
  final int eNoSys;

  /// ECONNREFUSED.
  final int eConnRefused;

  /// What a connect can fail with at once: ECONNREFUSED, ENETUNREACH,
  /// EHOSTUNREACH, EADDRNOTAVAIL, EACCES, EPERM, ETIMEDOUT.
  final Set<int> hardConnectErrors;

  /// What a send fails with on a dead connection: EPIPE, ECONNRESET,
  /// ENOTCONN.
  final Set<int> hardWriteErrors;

  /// FIONREAD.
  final int fionread;

  /// Whether `struct epoll_event` is packed (12 bytes: x86 and x86-64) or
  /// has its 64-bit data aligned to 8 (16 bytes: ARM, RISC-V).
  final bool packedEpoll;

  /// AF_INET.
  static const afInet = 2;

  /// SOCK_STREAM.
  static const sockStream = 1;

  /// IPPROTO_TCP.
  static const ipprotoTcp = 6;

  /// TCP_NODELAY.
  static const tcpNodelay = 1;

  /// SHUT_RDWR.
  static const shutRdwr = 2;

  /// F_GETFL.
  static const fGetfl = 3;

  /// F_SETFL.
  static const fSetfl = 4;

  /// F_SETFD.
  static const fSetfd = 2;

  /// FD_CLOEXEC.
  static const fdCloexec = 1;

  /// SOCK_NONBLOCK (Linux, Android).
  static const linuxSockNonblock = 0x800;

  /// SOCK_CLOEXEC and O_CLOEXEC (Linux, Android).
  static const linuxSockCloexec = 0x80000;

  /// The platform's numbers, or null where the engine does not run.
  static final Posix? current = () {
    if (Platform.isMacOS || Platform.isIOS) return const Posix._darwin();
    if (Platform.isLinux || Platform.isAndroid) {
      final abi = Abi.current();
      final packed =
          abi == Abi.linuxX64 ||
          abi == Abi.linuxIA32 ||
          abi == Abi.androidX64 ||
          abi == Abi.androidIA32;
      return Posix._linux(packedEpoll: packed);
    }
    return null;
  }();

  /// The calling thread's errno, read right after a failed call.
  ///
  /// Only a hint: the VM may run between the call and this read (a
  /// safepoint for a collection started by another isolate of the group)
  /// and change it. Callers trust it for EAGAIN and EINTR and confirm
  /// anything else with [pendingError].
  int get errno {
    if (darwin) return _errnoDarwin().value;
    return Platform.isAndroid ? _errnoBionic().value : _errnoGlibc().value;
  }

  /// The socket's pending error (SO_ERROR, which clears it), or 0. Read
  /// through the return value, not errno.
  int pendingError(int fd) {
    final value = Int32List(1);
    final length = Uint32List(1)..[0] = 4;
    final r = sysGetsockopt(
      fd,
      solSocket,
      soError,
      value.buffer.asUint8List().address,
      length.address,
    );
    return r == 0 ? value[0] : 0;
  }

  /// The C library's text for [code].
  static String describe(int code) {
    final text = _strerror(code);
    if (text.address == 0) return 'errno $code';
    var length = 0;
    while (text[length] != 0) {
      length++;
    }
    return String.fromCharCodes(text.asTypedList(length));
  }

  /// A `sockaddr_in` or `sockaddr_in6` for [raw] (4 or 16 bytes in network
  /// order) and [port].
  Uint8List sockaddr(Uint8List raw, int port) {
    final v6 = raw.length == 16;
    final out = Uint8List(v6 ? 28 : 16);
    if (darwin) {
      out[0] = out.length; // sin_len
      out[1] = v6 ? afInet6 : afInet;
    } else {
      // sa_family_t is a host-order u16; every ABI here is little-endian.
      out[0] = v6 ? afInet6 : afInet;
      out[1] = 0;
    }
    // Port in network (big-endian) order.
    out[2] = (port >> 8) & 0xff;
    out[3] = port & 0xff;
    if (v6) {
      // flowinfo (4..7) and scope id (24..27) stay zero.
      out.setRange(8, 24, raw);
    } else {
      out.setRange(4, 8, raw);
    }
    return out;
  }
}
