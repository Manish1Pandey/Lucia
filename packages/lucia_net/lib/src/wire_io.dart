import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

/// A connected socket as the HTTP engine uses it: read as a stream, [add],
/// [addStream], [destroy], [done], [setOption]. [Wire] runs on a `dart:io`
/// [RawSocket]; `NativeWire` (wire_native.dart) on a socket of its own.
abstract base class WireBase extends Stream<Uint8List> {
  /// Completes when the socket is closed (with an error after a write
  /// error).
  Future<void> get done;

  /// Sets a socket option, as [Socket.setOption].
  bool setOption(SocketOption option, bool enabled);

  /// Writes [data] (later, in order, when the socket cannot take it now).
  void add(List<int> data);

  /// Writes every chunk of [stream]; completes once all of it is written,
  /// or with the stream's error.
  Future<void> addStream(Stream<List<int>> stream);

  /// Closes the socket at once in both directions; unwritten bytes are
  /// dropped. The read stream ends after this.
  void destroy();
}

/// A connected socket for the HTTP engine, on top of a [RawSocket]: the
/// part of [Socket] the engine uses (read as a stream, [add], [addStream],
/// [destroy], [done], [setOption]), with one difference that matters for
/// speed: large reads are capped at [readCap] bytes.
///
/// A [Socket] reads everything the system has buffered in one go, so a
/// large answer on a fast link comes in a few lists of several megabytes,
/// each a fresh allocation. Reads of at most [readCap] are handled far
/// more cheaply; on the bench Mac a 5 MiB body arrived about 25% sooner
/// (copy included) than through a [Socket] (A/B, 9 rounds: 1.36 ms
/// against 1.92 uncapped; 512 KiB the same, 1 and 2 MiB slower).
final class Wire extends WireBase {
  /// Wraps the connected [raw] socket and starts listening to it.
  Wire(this._raw) {
    _raw.writeEventsEnabled = false;
    // Never cancelled: its end (after [destroy] too) ends the read stream.
    // ignore: cancel_subscriptions
    _raw.listen(
      _onEvent,
      onError: _onError,
      onDone: _onRawDone,
      cancelOnError: false,
    );
  }

  final RawSocket _raw;

  /// The most bytes one read takes.
  static const readCap = 256 * 1024;

  late final StreamController<Uint8List> _in = StreamController(
    sync: true,
    onPause: () => _setReading(false),
    onResume: () {
      _setReading(true);
      _read();
    },
  );

  final Completer<void> _done = Completer<void>();

  /// Completes when the socket is closed (with an error after a write
  /// error).
  @override
  Future<void> get done => _done.future;

  /// Bytes waiting to be written, each with how much of it is written.
  final Queue<_Out> _pending = Queue();
  int _pendingBytes = 0;

  /// [addStream] pauses its source past this many unwritten bytes.
  static const _highWater = 1 << 20;

  void Function()? _onDrained;

  /// Stops the source of an [addStream] in progress (on [destroy]).
  void Function()? _stopSource;
  bool _closed = false;
  bool _readClosed = false;

  void _setReading(bool on) {
    if (!_closed) _raw.readEventsEnabled = on;
  }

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

  /// Sets a socket option, as [Socket.setOption].
  @override
  bool setOption(SocketOption option, bool enabled) =>
      _raw.setOption(option, enabled);

  void _onEvent(RawSocketEvent event) {
    switch (event) {
      case RawSocketEvent.read:
        _read();
      case RawSocketEvent.write:
        _flush();
      case RawSocketEvent.readClosed:
        _readClosed = true;
        _read();
        _endInput();
      case RawSocketEvent.closed:
        _endInput();
        _finish(null, null);
    }
  }

  void _read() {
    while (!_closed && _in.hasListener && !_in.isPaused) {
      final Uint8List? data;
      try {
        // Exactly what is there, at most [readCap]. Not `read()`: it joins
        // up to 4 MiB of reads into one more copy. Not `read(readCap)`
        // always: that sets aside [readCap] bytes for every small answer.
        final available = _raw.available();
        if (available <= 0) break;
        data = _raw.read(available > readCap ? readCap : available);
      } catch (error, stack) {
        _onError(error, stack);
        return;
      }
      if (data == null) break;
      _in.add(data);
    }
    if (_readClosed && !_in.isPaused) _endInput();
  }

  void _endInput() {
    if (_in.isClosed || _in.isPaused) return;
    unawaited(_in.close());
  }

  void _onError(Object error, StackTrace stack) {
    if (!_in.isClosed) _in.addError(error, stack);
    _finish(error, stack);
  }

  void _onRawDone() {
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

  /// Writes [data] (later, in order, when the socket cannot take it now).
  @override
  void add(List<int> data) {
    if (_closed || data.isEmpty) return;
    var offset = 0;
    if (_pending.isEmpty) {
      try {
        offset = _raw.write(data);
      } catch (error, stack) {
        _writeFailed(error, stack);
        return;
      }
      if (offset == data.length) return;
    }
    _pending.add(_Out(data, offset));
    _pendingBytes += data.length - offset;
    _raw.writeEventsEnabled = true;
  }

  void _flush() {
    while (_pending.isNotEmpty && !_closed) {
      final out = _pending.first;
      final data = out.data;
      final offset = out.offset;
      final int n;
      try {
        n = _raw.write(data, offset);
      } catch (error, stack) {
        _writeFailed(error, stack);
        return;
      }
      _pendingBytes -= n;
      if (offset + n < data.length) {
        out.offset = offset + n;
        _raw.writeEventsEnabled = true;
        return;
      }
      _pending.removeFirst();
    }
    if (_closed) return;
    _raw.writeEventsEnabled = false;
    final drained = _onDrained;
    _onDrained = null;
    drained?.call();
  }

  void _writeFailed(Object error, StackTrace stack) {
    _onError(error, stack);
    destroy();
  }

  /// Writes every chunk of [stream]; completes once all of it is written,
  /// or with the stream's error. Its source is paused while too much is
  /// waiting to be written.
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

  /// Closes the socket at once in both directions; unwritten bytes are
  /// dropped. The read stream ends after this.
  @override
  void destroy() {
    if (_closed) return;
    _closed = true;
    _pending.clear();
    _pendingBytes = 0;
    unawaited(_raw.close());
    _onDrained = null;
    final stop = _stopSource;
    _stopSource = null;
    stop?.call();
  }
}

/// Bytes waiting to be written, and how much of them is written.
final class _Out {
  _Out(this.data, this.offset);
  final List<int> data;
  int offset;
}
