// The native socket engine for plain `http://` on macOS, iOS, Android and
// Linux. Internal.
//
// A non-blocking TCP socket of our own, driven by NativePoller. What it
// buys over a dart:io socket: [NativeWire.destroy] shuts the socket down
// with a system call on the calling thread, so the peer sees the end in
// the cancel's own turn. A dart:io socket closes by posting a message to
// dart:io's I/O thread, which closes the fd when it wakes. HTTPS stays on
// dart:io (TLS stays in the SDK).
import 'dart:async';
import 'dart:collection';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'native_poller.dart';
import 'native_posix.dart';
import 'wire_io.dart';

/// Opens a native connection to [host]:[port]. [future] completes with
/// the connected socket, with null when the native engine cannot make this
/// connection (the caller then uses `dart:io`), or with the error `dart:io`
/// would give. [cancel] stops it (the future then fails with
/// "Connection aborted").
final class NativeConnect implements PollTarget {
  /// Starts connecting.
  NativeConnect(this._poller, this.host, this.port) {
    unawaited(_start());
  }

  final NativePoller _poller;

  /// The host, a name or a numeric address.
  final String host;

  /// The port.
  final int port;
  final Completer<NativeWire?> _result = Completer();

  /// The outcome (see the class comment).
  Future<NativeWire?> get future => _result.future;

  List<InternetAddress> _addresses = const [];
  int _next = 0;
  Object? _lastError;
  int _fd = -1;
  int _id = 0;
  InternetAddress? _address;

  Future<void> _start() async {
    final literal = InternetAddress.tryParse(host);
    if (literal != null) {
      _addresses = [literal];
    } else {
      try {
        _addresses = await InternetAddress.lookup(host);
      } catch (error, stack) {
        if (!_result.isCompleted) _result.completeError(error, stack);
        return;
      }
    }
    if (_result.isCompleted) return;
    _tryNext();
  }

  void _tryNext() {
    final os = _poller.os;
    while (_next < _addresses.length) {
      final address = _addresses[_next++];
      final type = address.type;
      if (type == InternetAddressType.unix ||
          (type == InternetAddressType.IPv6 && address.isLinkLocal)) {
        // Unix sockets and scoped IPv6 (the scope id is not public): dart:io.
        _result.complete(null);
        return;
      }
      final v6 = type == InternetAddressType.IPv6;
      final fd = sysSocket(
        v6 ? os.afInet6 : Posix.afInet,
        os.darwin
            ? Posix.sockStream
            : Posix.sockStream |
                  Posix.linuxSockNonblock |
                  Posix.linuxSockCloexec,
        0,
      );
      if (fd < 0) {
        final e = os.errno;
        if (e == os.eAfNoSupport || e == os.eProtoNoSupport || e == os.eNoSys) {
          _result.complete(null);
          return;
        }
        _lastError = _osError(e, address);
        continue;
      }
      final one = Int32List(1)..[0] = 1;
      if (os.darwin) {
        sysFcntl(fd, Posix.fSetfd, Posix.fdCloexec);
        final flags = sysFcntl(fd, Posix.fGetfl, 0);
        // A peer reset must never raise SIGPIPE.
        if (flags < 0 ||
            sysFcntl(fd, Posix.fSetfl, flags | os.oNonblock) < 0 ||
            sysSetsockopt(
                  fd,
                  os.solSocket,
                  os.soNoSigpipe,
                  one.buffer.asUint8List().address,
                  4,
                ) !=
                0) {
          sysClose(fd);
          _result.complete(null);
          return;
        }
      }
      sysSetsockopt(
        fd,
        Posix.ipprotoTcp,
        Posix.tcpNodelay,
        one.buffer.asUint8List().address,
        4,
      );
      final sockaddr = os.sockaddr(address.rawAddress, port);
      final r = sysConnect(fd, sockaddr.address, sockaddr.length);
      final e = r == 0 ? 0 : os.errno;
      if (r != 0 && e != os.eInProgress && e != os.eIntr) {
        // errno is a hint (see Posix.errno): trust it only for the
        // failures a connect gives at once, else ask the socket.
        final failed = os.hardConnectErrors.contains(e)
            ? e
            : os.pendingError(fd);
        if (failed != 0 ||
            e == os.eAfNoSupport ||
            e == os.eProtoNoSupport ||
            e == os.eNoSys) {
          sysClose(fd);
          if (failed == 0) {
            _result.complete(null);
            return;
          }
          _lastError = _osError(failed, address);
          continue;
        }
        // Otherwise treat it as in progress: the event says how it ended.
      }
      // Registered only once the connect is under way: epoll reports a
      // socket that has not started connecting as hung up. Readiness that
      // came in between is reported when it is added.
      final id = _poller.add(fd, this, connecting: true);
      if (id == 0) {
        sysClose(fd);
        _result.complete(null);
        return;
      }
      _fd = fd;
      _id = id;
      _address = address;
      _readDisarmed = false;
      if (r == 0) {
        _connected();
        return;
      }
      // In progress: wait for the event.
      return;
    }
    _result.completeError(
      _lastError ??
          SocketException('Failed host lookup: \'$host\'', port: port),
    );
  }

  SocketException _osError(int e, InternetAddress address) {
    final text = Posix.describe(e);
    return SocketException(
      text,
      osError: OSError(text, e),
      address: address,
      port: port,
    );
  }

  void _drop() {
    if (_fd < 0) return;
    _poller.discard(_fd, _id);
    _fd = -1;
    _id = 0;
  }

  /// Whether an event since registration disarmed the fd's reads (see
  /// NativeWire.onReady).
  bool _readDisarmed = false;

  void _connected() {
    final wire = NativeWire._(
      _poller,
      _fd,
      _id,
      _address!,
      port,
      readArmed: !_readDisarmed,
    );
    _fd = -1;
    _id = 0;
    _result.complete(wire);
  }

  @override
  void onReady(int bits) {
    if (_fd < 0 || _result.isCompleted) return;
    final os = _poller.os;
    if (!os.darwin || bits & (Ready.read | Ready.eof | Ready.error) != 0) {
      _readDisarmed = true;
    }
    var error = os.pendingError(_fd);
    if (error == 0) {
      if (bits & Ready.write != 0 && bits & Ready.eof == 0) {
        _connected();
        return;
      }
      if (bits & (Ready.eof | Ready.error) == 0) {
        // Not the end of the connect: wait on (epoll: armed again).
        if (!os.darwin) _poller.rearm(_fd, _id, read: true, write: true);
        return;
      }
      error = os.eConnRefused;
    }
    final address = _address!;
    _drop();
    _lastError = _osError(error, address);
    _tryNext();
  }

  @override
  void onPollFailed(Object error, StackTrace stack) {
    _drop();
    if (!_result.isCompleted) _result.completeError(error, stack);
  }

  /// Stops the attempt: the socket in progress is closed and [future]
  /// fails with "Connection aborted" (unless it completed already).
  void cancel() {
    if (_result.isCompleted) return;
    _drop();
    _result.completeError(const SocketException('Connection aborted'));
  }
}

/// A connected native socket with the surface the engine uses (see
/// [WireBase]); same behaviour as [Wire], reads capped at [Wire.readCap].
final class NativeWire extends WireBase implements PollTarget, Finalizable {
  NativeWire._(
    this._poller,
    this._fd,
    this._id,
    this.address,
    this.port, {
    required bool readArmed,
  }) {
    _poller.retarget(_id, this);
    if (!readArmed) {
      // An event during the connect disarmed the fd: nothing has been read
      // yet, so arm it again (it reports at once if bytes are there).
      _armed = 0;
      _drained = true;
      _rearm();
    }
    // If the isolate group goes away first (hot restart), the fd is closed.
    _closer.attach(this, Pointer.fromAddress(_fd), detach: this);
  }

  static final NativeFinalizer _closer = NativeFinalizer(closeFinalizer);

  final NativePoller _poller;
  final int _fd;
  final int _id;

  /// The peer.
  final InternetAddress address;

  /// The peer's port.
  final int port;

  late final StreamController<Uint8List> _in = StreamController(
    sync: true,
    onListen: _read,
    onResume: _read,
  );

  final Completer<void> _done = Completer<void>();

  @override
  Future<void> get done => _done.future;

  final Queue<_Out> _pending = Queue();
  int _pendingBytes = 0;

  /// [addStream] pauses its source past this many unwritten bytes.
  static const _highWater = 1 << 20;

  void Function()? _onDrained;
  void Function()? _stopSource;
  bool _closed = false;
  bool _readClosed = false;
  bool _eofSeen = false;
  bool _writeArmed = false;

  final Int32List _available = Int32List(1);

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _in.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  bool setOption(SocketOption option, bool enabled) {
    if (_closed) return false;
    if (option != SocketOption.tcpNoDelay) {
      throw UnsupportedError('Socket option $option');
    }
    final value = Int32List(1)..[0] = enabled ? 1 : 0;
    return sysSetsockopt(
          _fd,
          Posix.ipprotoTcp,
          Posix.tcpNodelay,
          value.buffer.asUint8List().address,
          4,
        ) ==
        0;
  }

  @override
  void onReady(int bits) {
    if (_closed) return;
    final reading = bits & (Ready.read | Ready.eof | Ready.error) != 0;
    // The event disarmed the fd (kqueue: its read filter, after a read
    // event; epoll: everything, after any event).
    if (!_poller.os.darwin) {
      _armed = 0;
    } else if (reading) {
      _armed &= ~_maskRead;
    }
    if (bits & Ready.eof != 0) _eofSeen = true;
    if (bits & Ready.write != 0) {
      _writeArmed = false;
      if (_pending.isNotEmpty) _flush();
    }
    if (reading) {
      _read();
    } else {
      _rearm();
    }
  }

  static const _maskRead = 1;
  static const _maskWrite = 2;

  /// What the fd reports now ([_maskRead], [_maskWrite]; see
  /// NativePoller.rearm). Writes are tracked on epoll only: kqueue asks for
  /// each write event (NativePoller.wantWrite).
  int _armed = _maskRead;

  /// Whether the last read emptied the socket (so it may report again).
  bool _drained = false;

  void _rearm() {
    if (_closed) return;
    final darwin = _poller.os.darwin;
    // Reads only once drained (a paused reader resumes by reading), and
    // never after the end (it would report the end again and again).
    final read = _drained && !_readClosed;
    // epoll's one-shot also covers writes: arm them while bytes wait.
    final write = !darwin && _pending.isNotEmpty;
    final want = (read ? _maskRead : 0) | (write ? _maskWrite : 0);
    if (want & ~_armed == 0) return;
    _armed |= want;
    _poller.rearm(
      _fd,
      _id,
      read: _armed & _maskRead != 0,
      write: _armed & _maskWrite != 0,
    );
  }

  @override
  void onPollFailed(Object error, StackTrace stack) {
    _onError(error, stack);
    destroy();
  }

  SocketException _osError(String what, int e) => SocketException(
    what,
    osError: OSError(Posix.describe(e), e),
    address: address,
    port: port,
  );

  void _read() {
    final os = _poller.os;
    _drained = false;
    while (!_closed && !_readClosed && _in.hasListener && !_in.isPaused) {
      if (sysIoctl(_fd, os.fionread, _available.address) != 0) {
        final hint = os.errno;
        final pending = os.pendingError(_fd);
        _readFailed(pending != 0 ? pending : hint);
        return;
      }
      final available = _available[0];
      // Nothing buffered: wait for the next edge, unless the peer has
      // ended (then one read sees the end, or a byte that came first).
      if (available <= 0 && !_eofSeen) {
        _drained = true;
        break;
      }
      final want = available <= 0
          ? 1
          : (available > Wire.readCap ? Wire.readCap : available);
      final data = Uint8List(want);
      final n = sysRead(_fd, data.address, want);
      if (n > 0) {
        _in.add(n == want ? data : Uint8List.sublistView(data, 0, n));
        continue;
      }
      if (n == 0) {
        _readClosed = true;
        break;
      }
      final e = os.errno;
      if (e == os.eIntr) continue;
      // errno is a hint (see Posix.errno): an error is confirmed by the
      // socket's pending error. With bytes announced, a failed read is an
      // error whatever errno says.
      final pending = e == os.eAgain ? 0 : os.pendingError(_fd);
      if (pending == 0 && available <= 0) {
        _eofSeen = false;
        _drained = true;
        break;
      }
      _readFailed(pending != 0 ? pending : e);
      return;
    }
    if (_readClosed && !_closed && !_in.isPaused && !_in.isClosed) {
      unawaited(_in.close());
    }
    _rearm();
  }

  void _readFailed(int e) {
    _onError(_osError('Read failed', e), StackTrace.current);
    destroy();
  }

  void _onError(Object error, StackTrace stack) {
    if (!_in.isClosed) _in.addError(error, stack);
    _finish(error, stack);
  }

  void _onClosed() {
    if (!_in.isClosed) unawaited(_in.close());
    _finish(null, null);
  }

  void _finish(Object? error, StackTrace? stack) {
    final drained = _onDrained;
    _onDrained = null;
    drained?.call();
    if (_done.isCompleted) return;
    if (error == null) {
      _done.complete();
    } else {
      _done.completeError(error, stack);
    }
  }

  /// Sends from [offset]; the bytes taken (0 when the buffer is full).
  int _send(Uint8List data, int offset) {
    final os = _poller.os;
    final view = offset == 0 ? data : Uint8List.sublistView(data, offset);
    while (true) {
      final n = sysSend(_fd, view.address, view.length, os.msgNoSignal);
      if (n >= 0) return n;
      final e = os.errno;
      if (e == os.eIntr) continue;
      if (e == os.eAgain) return 0;
      // errno is a hint (see Posix.errno): fail only on the socket's own
      // pending error; otherwise wait for writability (a dead peer also
      // ends the read side, which ends the connection).
      final pending = os.pendingError(_fd);
      if (pending != 0) throw _osError('Write failed', pending);
      if (os.hardWriteErrors.contains(e)) throw _osError('Write failed', e);
      return 0;
    }
  }

  @override
  void add(List<int> data) {
    if (_closed || data.isEmpty) return;
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    var offset = 0;
    if (_pending.isEmpty) {
      try {
        offset = _send(bytes, 0);
      } catch (error, stack) {
        _writeFailed(error, stack);
        return;
      }
      if (offset == bytes.length) return;
    }
    _pending.add(_Out(bytes, offset));
    _pendingBytes += bytes.length - offset;
    _armWrite();
  }

  void _armWrite() {
    if (_writeArmed) return;
    _writeArmed = true;
    _poller.wantWrite(_fd, _id);
    // epoll: arm the fd for the write event.
    if (!_poller.os.darwin) _rearm();
  }

  void _flush() {
    while (_pending.isNotEmpty && !_closed) {
      final out = _pending.first;
      final data = out.data;
      final offset = out.offset;
      final int n;
      try {
        n = _send(data, offset);
      } catch (error, stack) {
        _writeFailed(error, stack);
        return;
      }
      _pendingBytes -= n;
      if (offset + n < data.length) {
        out.offset = offset + n;
        _armWrite();
        return;
      }
      _pending.removeFirst();
    }
    if (_closed) return;
    final drained = _onDrained;
    _onDrained = null;
    drained?.call();
  }

  void _writeFailed(Object error, StackTrace stack) {
    _onError(error, stack);
    destroy();
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) {
    final out = Completer<void>();
    late final StreamSubscription<List<int>> source;
    void complete() {
      _stopSource = null;
      if (!out.isCompleted) out.complete();
    }

    source = stream.listen(
      (data) {
        if (_closed) return;
        add(data);
        if (_pendingBytes > _highWater) {
          source.pause();
          _onDrained = () {
            if (_closed) {
              unawaited(source.cancel());
              complete();
            } else {
              source.resume();
            }
          };
        }
      },
      onError: (Object error, StackTrace stack) {
        _stopSource = null;
        if (!out.isCompleted) out.completeError(error, stack);
      },
      onDone: () {
        if (_pending.isEmpty || _closed) {
          complete();
        } else {
          _onDrained = complete;
        }
      },
      cancelOnError: true,
    );
    _stopSource = () {
      unawaited(source.cancel());
      complete();
    };
    return out.future;
  }

  /// Shuts the socket down at once, on this thread: the peer sees the end
  /// in this turn. Unwritten bytes are dropped; the read stream ends in a
  /// later turn.
  @override
  void destroy() {
    if (_closed) return;
    _closed = true;
    _pending.clear();
    _pendingBytes = 0;
    _closer.detach(this);
    _poller.close(_fd, _id, _onClosed);
    _onDrained = null;
    final stop = _stopSource;
    _stopSource = null;
    stop?.call();
  }
}

/// Bytes waiting to be written, and how much of them is written.
final class _Out {
  _Out(this.data, this.offset);
  final Uint8List data;
  int offset;
}
