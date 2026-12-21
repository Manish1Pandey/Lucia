// Readiness for the native socket engine (wire_native.dart). Internal.
//
// One poller per isolate that uses the engine: a kqueue (Darwin) or epoll
// (Linux, Android) set, edge-triggered, and one helper isolate that blocks
// in it and posts what became ready to this isolate's port. Registrations
// are made from this isolate straight into the kernel set (kevent and
// epoll_ctl are thread-safe), so nothing has to wake the helper for them;
// a self-pipe in the set wakes it only to make it exit.
//
// Every registration carries an id, never reused, and every event the
// helper posts carries that id: an event for a socket closed meanwhile
// finds no target and is dropped, even if the kernel has already given the
// same fd number to a new socket.
import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'native_posix.dart';

/// Ready bits posted for a registration.
abstract final class Ready {
  /// Bytes (or the end) can be read.
  static const read = 1;

  /// Bytes can be written (or the connect finished).
  static const write = 2;

  /// The peer ended its side.
  static const eof = 4;

  /// The socket has an error.
  static const error = 8;
}

/// What a registration reports to.
abstract interface class PollTarget {
  /// [bits] of [Ready] became true.
  void onReady(int bits);

  /// The poller cannot deliver events any more (its helper failed to
  /// start).
  void onPollFailed(Object error, StackTrace stack);
}

/// The poller of this isolate (see the file comment).
final class NativePoller {
  NativePoller._(this.os) {
    final fds = Int32List(2);
    if (os.darwin) {
      final set = sysKqueue();
      if (set < 0) throw _unsupported('kqueue');
      _set = set;
      sysFcntl(set, Posix.fSetfd, Posix.fdCloexec);
      if (sysPipe(fds.address) != 0) {
        sysClose(set);
        throw _unsupported('pipe');
      }
      for (final fd in fds) {
        sysFcntl(fd, Posix.fSetfd, Posix.fdCloexec);
        sysFcntl(
          fd,
          Posix.fSetfl,
          sysFcntl(fd, Posix.fGetfl, 0) | os.oNonblock,
        );
      }
    } else {
      final set = sysEpollCreate1(Posix.linuxSockCloexec);
      if (set < 0) throw _unsupported('epoll_create1');
      _set = set;
      if (sysPipe2(fds.address, os.oNonblock | Posix.linuxSockCloexec) != 0) {
        sysClose(set);
        throw _unsupported('pipe2');
      }
    }
    _pipeRead = fds[0];
    _pipeWrite = fds[1];
    // Id 0 is the pipe.
    if (!_register(_pipeRead, 0, connecting: false)) {
      sysClose(_set);
      sysClose(_pipeRead);
      sysClose(_pipeWrite);
      throw _unsupported('register');
    }
    // Closed when the isolate group shuts down (hot restart, exit): the
    // poller lives in a static until then.
    for (final fd in [_set, _pipeRead, _pipeWrite]) {
      final holder = _Fd(fd);
      _holders.add(holder);
      _closer.attach(holder, Pointer.fromAddress(fd));
    }
    _port.keepIsolateAlive = false;
  }

  static final NativeFinalizer _closer = NativeFinalizer(closeFinalizer);
  final List<_Fd> _holders = [];

  static NativePoller? _instance;
  static bool _failed = false;

  /// This isolate's poller, or null where the native engine cannot run
  /// (not POSIX, a C symbol missing, the kernel refusing the set).
  static NativePoller? get instance {
    if (_failed) return null;
    final existing = _instance;
    if (existing != null) return existing;
    final os = Posix.current;
    if (os == null) {
      _failed = true;
      return null;
    }
    try {
      return _instance = NativePoller._(os);
    } on Object {
      _failed = true;
      return null;
    }
  }

  /// The poller if one was made in this isolate (for tests).
  static NativePoller? get existing => _instance;

  /// The platform's numbers.
  final Posix os;
  late final int _set;
  late final int _pipeRead;
  late final int _pipeWrite;
  late final RawReceivePort _port = RawReceivePort(
    _onMessage,
    'lucia_net poller',
  );
  final Map<int, PollTarget> _live = {};
  final Map<int, void Function()> _closing = {};

  /// The zone each registration was made in: its events run there, so its
  /// futures and streams (made in that zone) report errors there, as a
  /// `dart:io` socket's do.
  final Map<int, Zone> _zones = {};
  int _nextId = 1;
  int _helpers = 0;
  int _exitsAsked = 0;

  /// kevent changes (two entries) or one epoll_event.
  final Uint8List _change = Uint8List(64);

  /// Sockets registered now (for tests).
  int get liveCount => _live.length;

  /// Helper isolates running or starting, minus those asked to exit (for
  /// tests).
  int get helperCount => _helpers - _exitsAsked;

  static UnsupportedError _unsupported(String what) =>
      UnsupportedError('native sockets: $what failed');

  /// Registers [fd] (read readiness and end, and one write readiness when
  /// [connecting]) for [target]; returns its id, or 0 when the kernel
  /// refused it.
  int add(int fd, PollTarget target, {required bool connecting}) {
    final id = _nextId++;
    if (!_register(fd, id, connecting: connecting)) return 0;
    _live[id] = target;
    _zones[id] = Zone.current;
    if (_live.length == 1) {
      _port.keepIsolateAlive = true;
      if (_helpers - _exitsAsked <= 0) _spawn();
    }
    return id;
  }

  /// Points [id]'s events at [target] from now on.
  void retarget(int id, PollTarget target) {
    if (_live.containsKey(id)) _live[id] = target;
  }

  bool _register(int fd, int id, {required bool connecting}) {
    final b = _change.buffer.asByteData();
    if (os.darwin) {
      // The pipe stays level-triggered: two helpers may share it. A
      // socket's read filter reports once, then waits for [rearm] (the
      // reader has drained it), so a fast stream costs one message per
      // drain, not one per packet.
      _kevent(
        b,
        0,
        fd,
        _evfiltRead,
        id == 0 ? _evAdd : _evAdd | _evClear | _evDispatch,
        id,
      );
      var n = 1;
      if (connecting) {
        _kevent(b, 32, fd, _evfiltWrite, _evAdd | _evOneshot, id);
        n = 2;
      }
      return sysKevent(_set, _change.address, n, nullptr, 0, nullptr) == 0;
    }
    // Edge-triggered and one-shot read, write and end: after one event the
    // fd waits for [rearm]. A write edge comes only after a write found the
    // send buffer full (and once when connected).
    _epollEvent(b, id == 0 ? _epollIn : _epollAll, id);
    return sysEpollCtl(_set, _epollCtlAdd, fd, _change.address) == 0;
  }

  /// Lets [fd] report again after an event: its reads ([read]) and, on
  /// epoll, its writes too ([write]: epoll's one-shot covers both).
  void rearm(int fd, int id, {required bool read, required bool write}) {
    final b = _change.buffer.asByteData();
    if (os.darwin) {
      if (!read) return;
      _kevent(b, 0, fd, _evfiltRead, _evEnable, id);
      sysKevent(_set, _change.address, 1, nullptr, 0, nullptr);
      return;
    }
    if (!read && !write) return;
    _epollEvent(
      b,
      (read ? _epollIn | _epollRdHup : 0) |
          (write ? _epollOut : 0) |
          _epollEt |
          _epollOneshot,
      id,
    );
    sysEpollCtl(_set, _epollCtlMod, fd, _change.address);
  }

  /// Asks for one write-readiness event for [fd] (after a write found the
  /// send buffer full). epoll reports it without asking.
  void wantWrite(int fd, int id) {
    if (!os.darwin) return;
    final b = _change.buffer.asByteData();
    _kevent(b, 0, fd, _evfiltWrite, _evAdd | _evOneshot, id);
    sysKevent(_set, _change.address, 1, nullptr, 0, nullptr);
  }

  /// Ends [fd]: shutdown first (the peer sees the end now, in this turn),
  /// then out of the kernel set, then close, so the fd number is never
  /// reused while the set still watches it. [onClosed] runs in a later
  /// event-loop turn, as the end of a `dart:io` socket does.
  void close(int fd, int id, void Function() onClosed) {
    sysShutdown(fd, Posix.shutRdwr);
    _forget(fd, id);
    sysClose(fd);
    final zone = _zones[id] ?? Zone.current;
    _zones.remove(id);
    _closing[id] = identical(zone, Zone.root)
        ? onClosed
        : () => zone.runGuarded(onClosed);
    _port.keepIsolateAlive = true;
    _port.sendPort.send(-id);
  }

  /// Like [close] without the shutdown and the callback (a socket that
  /// never connected).
  void discard(int fd, int id) {
    _forget(fd, id);
    sysClose(fd);
  }

  void _forget(int fd, int id) {
    // kqueue drops an fd's filters when it is closed; epoll is told.
    if (!os.darwin && id != 0) {
      sysEpollCtl(_set, _epollCtlDel, fd, _change.address);
    }
    _zones.remove(id);
    if (_live.remove(id) != null && _live.isEmpty) {
      _port.keepIsolateAlive = _closing.isNotEmpty;
      _stopHelpers();
    }
  }

  void _spawn() {
    _helpers++;
    Isolate.spawn(
      _pollMain,
      _PollArgs(_port.sendPort, _set, _pipeRead, os.darwin, os.packedEpoll),
      onExit: _port.sendPort,
      debugName: 'lucia_net poller',
    ).then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {
        _helpers--;
        for (final entry in [..._live.entries]) {
          final PollTarget target = entry.value;
          (_zones[entry.key] ?? Zone.current).runGuarded(
            () => target.onPollFailed(error, stack),
          );
        }
      },
    );
  }

  /// One exit byte per running helper: whichever helper reads one exits
  /// (they share the set and the port, so any of them may go).
  void _stopHelpers() {
    final running = _helpers - _exitsAsked;
    if (running <= 0) return;
    final bytes = Uint8List(running)..fillRange(0, running, 1);
    final n = sysWrite(_pipeWrite, bytes.address, running);
    if (n > 0) _exitsAsked += n;
  }

  void _onMessage(Object? message) {
    if (message is int) {
      if (message < 0) {
        final done = _closing.remove(-message);
        if (_closing.isEmpty && _live.isEmpty) _port.keepIsolateAlive = false;
        done?.call();
        return;
      }
      _dispatch(message);
    } else if (message is Int64List) {
      for (final m in message) {
        _dispatch(m);
      }
    } else if (message == null) {
      // A helper exited: asked to, or on its own (then another starts
      // while sockets need it).
      _helpers--;
      if (_exitsAsked > 0) _exitsAsked--;
      if (_live.isNotEmpty && _helpers - _exitsAsked <= 0) _spawn();
    }
  }

  void _dispatch(int message) {
    final id = message >> 4;
    final target = _live[id];
    if (target == null) return;
    final zone = _zones[id]!;
    if (identical(zone, Zone.current)) {
      target.onReady(message & 15);
    } else {
      zone.runUnaryGuarded(target.onReady, message & 15);
    }
  }

  // kqueue constants (the same on macOS and iOS).
  static const _evfiltRead = -1;
  static const _evfiltWrite = -2;
  static const _evAdd = 0x1;
  static const _evEnable = 0x4;
  static const _evDispatch = 0x80;
  static const _evOneshot = 0x10;
  static const _evClear = 0x20;
  static const _evError = 0x4000;
  static const _evEof = 0x8000;

  // epoll constants.
  static const _epollIn = 0x1;
  static const _epollOut = 0x4;
  static const _epollErr = 0x8;
  static const _epollHup = 0x10;
  static const _epollRdHup = 0x2000;
  static const _epollEt = 1 << 31;
  static const _epollOneshot = 1 << 30;
  static const _epollAll =
      _epollIn | _epollOut | _epollRdHup | _epollEt | _epollOneshot;
  static const _epollCtlAdd = 1;
  static const _epollCtlDel = 2;
  static const _epollCtlMod = 3;

  /// struct kevent: ident u64, filter i16, flags u16, fflags u32, data
  /// i64, udata u64 (32 bytes; Darwin runs only on 64-bit here).
  static void _kevent(
    ByteData b,
    int at,
    int fd,
    int filter,
    int flags,
    int id,
  ) {
    b
      ..setUint64(at, fd, Endian.host)
      ..setInt16(at + 8, filter, Endian.host)
      ..setUint16(at + 10, flags, Endian.host)
      ..setUint32(at + 12, 0, Endian.host)
      ..setInt64(at + 16, 0, Endian.host)
      ..setUint64(at + 24, id, Endian.host);
  }

  /// struct epoll_event: events u32, then data u64 at 4 (packed, x86) or 8.
  void _epollEvent(ByteData b, int events, int id) {
    b
      ..setUint32(0, events, Endian.host)
      ..setUint32(4, 0, Endian.host)
      ..setUint64(os.packedEpoll ? 4 : 8, id, Endian.host);
  }
}

final class _Fd implements Finalizable {
  _Fd(this.fd);
  final int fd;
}

final class _PollArgs {
  _PollArgs(this.port, this.set, this.pipe, this.darwin, this.packed);
  final SendPort port;
  final int set;
  final int pipe;
  final bool darwin;
  final bool packed;
}

/// Waits at most this long per call, so the helper returns to Dart now and
/// then and an isolate kill (hot restart, exit) always lands.
const _waitMs = 1000;
const _maxEvents = 64;

/// The helper isolate: waits on the set, posts `id << 4 | bits` for each
/// event (one int, or an [Int64List] for several), exits on a pipe byte.
void _pollMain(_PollArgs args) {
  final darwin = args.darwin;
  final size = darwin ? 32 : (args.packed ? 12 : 16);
  final events = sysMalloc(size * _maxEvents + 16 + 16);
  if (events.address == 0) return;
  // Freed below; if the isolate is killed in the loop (hot restart), the
  // finalizer frees it.
  final holder = _Fd(0);
  _freer.attach(holder, events.cast(), detach: holder);
  final timeout = events + size * _maxEvents; // struct timespec
  final scratch = timeout + 16;
  final t = timeout.cast<Int64>();
  t[0] = _waitMs ~/ 1000;
  t[1] = (_waitMs % 1000) * 1000000;
  final port = args.port;
  final dataAt = darwin ? 24 : (args.packed ? 4 : 8);
  var failures = 0;
  try {
    while (true) {
      final n = darwin
          ? keventWait(args.set, nullptr, 0, events, _maxEvents, timeout)
          : epollWait(args.set, events, _maxEvents, _waitMs);
      if (n < 0) {
        // EINTR; anything else repeating means the set is gone.
        if (++failures > 100) return;
        continue;
      }
      failures = 0;
      if (n == 0) continue;
      var exit = false;
      final out = Int64List(n);
      var count = 0;
      for (var i = 0; i < n; i++) {
        final e = events + i * size;
        final id =
            (e + dataAt).cast<Uint32>().value |
            ((e + dataAt + 4).cast<Uint32>().value << 32);
        if (id == 0) {
          // The pipe: an exit request.
          if (sysRead(args.pipe, scratch, 1) == 1) exit = true;
          continue;
        }
        var bits = 0;
        if (darwin) {
          final filter = (e + 8).cast<Int16>().value;
          final flags = (e + 10).cast<Uint16>().value;
          bits = filter == NativePoller._evfiltWrite ? Ready.write : Ready.read;
          if (flags & NativePoller._evEof != 0) bits |= Ready.eof;
          if (flags & NativePoller._evError != 0) bits |= Ready.error;
        } else {
          final ev = e.cast<Uint32>().value;
          if (ev & NativePoller._epollIn != 0) bits |= Ready.read;
          if (ev & NativePoller._epollOut != 0) bits |= Ready.write;
          if (ev & (NativePoller._epollRdHup | NativePoller._epollHup) != 0) {
            bits |= Ready.eof | Ready.read;
          }
          if (ev & NativePoller._epollErr != 0) {
            bits |= Ready.error | Ready.read | Ready.write;
          }
        }
        out[count++] = id << 4 | bits;
      }
      if (count == 1) {
        port.send(out[0]);
      } else if (count > 1) {
        port.send(count == n ? out : Int64List.sublistView(out, 0, count));
      }
      if (exit) return;
    }
  } finally {
    _freer.detach(holder);
    sysFree(events);
  }
}

final NativeFinalizer _freer = NativeFinalizer(
  Native.addressOf<NativeFunction<Void Function(Pointer<Uint8>)>>(
    sysFree,
  ).cast(),
);
