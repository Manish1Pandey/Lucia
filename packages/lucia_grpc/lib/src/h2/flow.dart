// Flow-control windows and the client stream state machine (RFC 9113
// 5.1, 5.2, 6.9). Pure maths, unit-tested on their own.
import 'frames.dart';

/// A window this side may send into: shrinks as DATA goes out, grows with
/// the peer's WINDOW_UPDATE and SETTINGS_INITIAL_WINDOW_SIZE changes.
final class SendWindow {
  /// Creates a window of [size] bytes.
  SendWindow(this.size);

  /// Bytes that may be sent now (negative after a SETTINGS decrease).
  int size;

  /// Applies a WINDOW_UPDATE; false when the window would pass 2^31-1
  /// (a FLOW_CONTROL_ERROR).
  bool grow(int increment) {
    if (size + increment > maxWindow) return false;
    size += increment;
    return true;
  }

  /// Applies a change of SETTINGS_INITIAL_WINDOW_SIZE ([delta] = new - old;
  /// may make the window negative); false on overflow.
  bool adjust(int delta) => grow(delta);

  /// Takes [n] bytes for DATA about to be sent.
  void use(int n) => size -= n;
}

/// A window the peer sends into: checks the peer keeps to it and decides
/// when to give credit back with WINDOW_UPDATE.
final class ReceiveWindow {
  /// Creates a window of [size] bytes (what this side advertised).
  ReceiveWindow(this.size) : _available = size;

  /// The window advertised.
  final int size;

  int _available;
  int _unacked = 0;

  /// What the peer may still send.
  int get available => _available;

  /// Bytes consumed but not yet given back.
  int get unacked => _unacked;

  /// The peer sent [n] bytes; false when it passed the window
  /// (a FLOW_CONTROL_ERROR).
  bool receive(int n) {
    _available -= n;
    return _available >= 0;
  }

  /// [n] received bytes were consumed. Returns the WINDOW_UPDATE increment
  /// to send now: 0 until half the window waits to be given back.
  int consume(int n) {
    _unacked += n;
    if (_unacked < (size >> 1)) return 0;
    return flush();
  }

  /// Gives back everything consumed so far; returns the increment (0 if
  /// none).
  int flush() {
    final increment = _unacked;
    _unacked = 0;
    _available += increment;
    return increment;
  }
}

/// Stream states for the side that opens the stream (RFC 9113 5.1).
enum StreamState {
  /// Not yet opened.
  idle,

  /// HEADERS sent, both sides may send.
  open,

  /// This side sent END_STREAM.
  halfClosedLocal,

  /// The peer sent END_STREAM.
  halfClosedRemote,

  /// Done.
  closed,
}

/// The state machine of one client-opened stream.
final class StreamMachine {
  /// Creates a stream in [StreamState.idle].
  StreamMachine();

  /// The current state.
  StreamState state = StreamState.idle;

  /// This side sends HEADERS (with END_STREAM when [endStream]).
  void sendHeaders({required bool endStream}) {
    if (state != StreamState.idle) {
      throw StateError('HEADERS on a $state stream');
    }
    state = endStream ? StreamState.halfClosedLocal : StreamState.open;
  }

  /// Whether this side may still send DATA.
  bool get canSend =>
      state == StreamState.open || state == StreamState.halfClosedRemote;

  /// This side sends END_STREAM (on DATA or trailers).
  void sendEnd() {
    state = switch (state) {
      StreamState.open => StreamState.halfClosedLocal,
      StreamState.halfClosedRemote => StreamState.closed,
      _ => throw StateError('END_STREAM on a $state stream'),
    };
  }

  /// The peer sent HEADERS or DATA ([endStream] when flagged). Returns an
  /// error code for a stream error, or null when allowed.
  int? receive({required bool endStream}) {
    switch (state) {
      case StreamState.open:
        if (endStream) state = StreamState.halfClosedRemote;
        return null;
      case StreamState.halfClosedLocal:
        if (endStream) state = StreamState.closed;
        return null;
      case StreamState.idle:
        return H2ErrorCode.protocolError;
      case StreamState.halfClosedRemote:
      case StreamState.closed:
        return H2ErrorCode.streamClosed;
    }
  }

  /// RST_STREAM sent or received.
  void reset() => state = StreamState.closed;
}
