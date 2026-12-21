// HTTP/2 frames (RFC 9113 section 4 and 6): constants, an incremental
// reader and a writer into a reused buffer. Written for Lucia.
import 'dart:typed_data';

/// Frame types (RFC 9113 6).
abstract final class FrameType {
  /// DATA.
  static const data = 0x0;

  /// HEADERS.
  static const headers = 0x1;

  /// PRIORITY (deprecated; ignored).
  static const priority = 0x2;

  /// RST_STREAM.
  static const rstStream = 0x3;

  /// SETTINGS.
  static const settings = 0x4;

  /// PUSH_PROMISE (push is disabled: a protocol error).
  static const pushPromise = 0x5;

  /// PING.
  static const ping = 0x6;

  /// GOAWAY.
  static const goAway = 0x7;

  /// WINDOW_UPDATE.
  static const windowUpdate = 0x8;

  /// CONTINUATION.
  static const continuation = 0x9;
}

/// Frame flags (RFC 9113 6).
abstract final class FrameFlag {
  /// END_STREAM (DATA, HEADERS).
  static const endStream = 0x1;

  /// ACK (SETTINGS, PING).
  static const ack = 0x1;

  /// END_HEADERS (HEADERS, CONTINUATION).
  static const endHeaders = 0x4;

  /// PADDED (DATA, HEADERS).
  static const padded = 0x8;

  /// PRIORITY (HEADERS).
  static const priority = 0x20;
}

/// Error codes (RFC 9113 7).
abstract final class H2ErrorCode {
  /// NO_ERROR.
  static const noError = 0x0;

  /// PROTOCOL_ERROR.
  static const protocolError = 0x1;

  /// INTERNAL_ERROR.
  static const internalError = 0x2;

  /// FLOW_CONTROL_ERROR.
  static const flowControlError = 0x3;

  /// SETTINGS_TIMEOUT.
  static const settingsTimeout = 0x4;

  /// STREAM_CLOSED.
  static const streamClosed = 0x5;

  /// FRAME_SIZE_ERROR.
  static const frameSizeError = 0x6;

  /// REFUSED_STREAM.
  static const refusedStream = 0x7;

  /// CANCEL.
  static const cancel = 0x8;

  /// COMPRESSION_ERROR.
  static const compressionError = 0x9;

  /// CONNECT_ERROR.
  static const connectError = 0xa;

  /// ENHANCE_YOUR_CALM.
  static const enhanceYourCalm = 0xb;

  /// INADEQUATE_SECURITY.
  static const inadequateSecurity = 0xc;

  /// HTTP_1_1_REQUIRED.
  static const http11Required = 0xd;

  static const _names = [
    'NO_ERROR',
    'PROTOCOL_ERROR',
    'INTERNAL_ERROR',
    'FLOW_CONTROL_ERROR',
    'SETTINGS_TIMEOUT',
    'STREAM_CLOSED',
    'FRAME_SIZE_ERROR',
    'REFUSED_STREAM',
    'CANCEL',
    'COMPRESSION_ERROR',
    'CONNECT_ERROR',
    'ENHANCE_YOUR_CALM',
    'INADEQUATE_SECURITY',
    'HTTP_1_1_REQUIRED',
  ];

  /// The RFC name of [code].
  static String name(int code) => code >= 0 && code < _names.length
      ? _names[code]
      : '0x${code.toRadixString(16)}';
}

/// SETTINGS identifiers (RFC 9113 6.5.2).
abstract final class SettingId {
  /// SETTINGS_HEADER_TABLE_SIZE.
  static const headerTableSize = 0x1;

  /// SETTINGS_ENABLE_PUSH.
  static const enablePush = 0x2;

  /// SETTINGS_MAX_CONCURRENT_STREAMS.
  static const maxConcurrentStreams = 0x3;

  /// SETTINGS_INITIAL_WINDOW_SIZE.
  static const initialWindowSize = 0x4;

  /// SETTINGS_MAX_FRAME_SIZE.
  static const maxFrameSize = 0x5;

  /// SETTINGS_MAX_HEADER_LIST_SIZE.
  static const maxHeaderListSize = 0x6;
}

/// The client connection preface (RFC 9113 3.4).
final Uint8List connectionPreface = Uint8List.fromList(
  'PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n'.codeUnits,
);

/// The largest window (RFC 9113 6.9.1).
const int maxWindow = 0x7fffffff;

/// The smallest and the largest allowed SETTINGS_MAX_FRAME_SIZE.
const int minMaxFrameSize = 16384, maxMaxFrameSize = 16777215;

/// A protocol error. With [streamId] 0 it is a connection error (GOAWAY);
/// otherwise a stream error (RST_STREAM on that stream).
final class H2Error implements Exception {
  /// Creates the error.
  const H2Error(this.code, this.message, {this.streamId = 0});

  /// The RFC 9113 error code ([H2ErrorCode]).
  final int code;

  /// What was wrong.
  final String message;

  /// The stream, or 0 for the whole connection.
  final int streamId;

  @override
  String toString() =>
      'H2Error(${H2ErrorCode.name(code)}'
      '${streamId == 0 ? '' : ', stream $streamId'}): $message';
}

/// What the [FrameReader] finds. Payload views are valid only during the
/// call (they may point into the read buffer).
abstract interface class FrameListener {
  /// A piece of a DATA frame's payload (padding removed). Pieces of one
  /// frame come in order; [onDataEnd] follows the last.
  void onDataPiece(int streamId, Uint8List piece);

  /// The DATA frame announced by [onDataStart] is complete.
  void onDataEnd(int streamId, bool endStream);

  /// A DATA frame starts; [flowLength] (its whole payload, padding
  /// included) counts against flow control.
  void onDataStart(int streamId, int flowLength);

  /// A HEADERS frame's header block fragment.
  void onHeaders(
    int streamId,
    Uint8List fragment,
    bool endStream,
    bool endHeaders,
  );

  /// A CONTINUATION frame's header block fragment.
  void onContinuation(int streamId, Uint8List fragment, bool endHeaders);

  /// RST_STREAM.
  void onRstStream(int streamId, int errorCode);

  /// SETTINGS ([settings] holds identifier, value pairs).
  void onSettings(bool ack, List<(int, int)> settings);

  /// PING with its 8-byte payload.
  void onPing(bool ack, Uint8List payload);

  /// GOAWAY.
  void onGoAway(int lastStreamId, int errorCode, Uint8List debugData);

  /// WINDOW_UPDATE ([increment] may be 0: the listener decides the error).
  void onWindowUpdate(int streamId, int increment);
}

/// Parses frames from the bytes of a connection, chunk by chunk, without
/// copying DATA payloads.
final class FrameReader {
  /// Creates a reader reporting to [listener]; frames larger than
  /// [maxFrameSize] (the SETTINGS_MAX_FRAME_SIZE this side sent) are a
  /// FRAME_SIZE_ERROR.
  FrameReader(this.listener, {this.maxFrameSize = minMaxFrameSize});

  /// Where frames go.
  final FrameListener listener;

  static final Uint8List _empty = Uint8List(0);

  /// The largest payload accepted.
  int maxFrameSize;

  final Uint8List _header = Uint8List(9);
  int _headerFill = 0;

  // The frame in progress.
  int _length = 0, _type = 0, _flags = 0, _stream = 0;
  bool _inFrame = false;

  // DATA in progress: bytes of data left, then padding left.
  int _dataLeft = 0, _padLeft = 0;
  bool _needPadLength = false;

  // Other frames: the payload collected so far.
  Uint8List? _payload;
  int _payloadFill = 0;

  // The stream whose header block is still open (CONTINUATION expected).
  int _continuation = 0;
  int _continuationFrames = 0;

  /// The most CONTINUATION frames one header block may have; more is a
  /// flood (ENHANCE_YOUR_CALM).
  static const maxContinuationFrames = 256;

  /// Receives stream-level errors (the frame is skipped, parsing goes on).
  /// Without it, they are thrown like connection errors.
  void Function(H2Error error)? onStreamError;

  void _streamError(H2Error error) {
    final handler = onStreamError;
    if (handler == null) throw error;
    handler(error);
  }

  /// Parses [chunk]. Throws [H2Error] on a connection error.
  void add(Uint8List chunk) {
    var at = 0;
    final end = chunk.length;
    while (at < end) {
      if (!_inFrame) {
        if (_headerFill == 0 && end - at >= 9) {
          _startFrame(chunk, at);
          at += 9;
        } else {
          final take = (9 - _headerFill) < (end - at)
              ? 9 - _headerFill
              : end - at;
          _header.setRange(_headerFill, _headerFill + take, chunk, at);
          _headerFill += take;
          at += take;
          if (_headerFill < 9) return;
          _headerFill = 0;
          _startFrame(_header, 0);
        }
        if (_inFrame && _length == 0 && _type != FrameType.data) {
          _finishFrame(_empty);
        } else if (_inFrame && _type == FrameType.data && _length == 0) {
          _finishData();
        }
        continue;
      }
      if (_type == FrameType.data) {
        at = _readData(chunk, at, end);
      } else {
        final payload = _payload;
        if (payload == null && _payloadFill == 0 && end - at >= _length) {
          if (_type == FrameType.windowUpdate && _length == 4) {
            // The most frequent frame while sending: read in place.
            _inFrame = false;
            listener.onWindowUpdate(_stream, _u32(chunk, at) & 0x7fffffff);
            at += 4;
            continue;
          }
          // The whole payload is in this chunk: no copy.
          final view = Uint8List.sublistView(chunk, at, at + _length);
          at += _length;
          _finishFrame(view);
        } else {
          final buffer = payload ?? (_payload = Uint8List(_length));
          final take = (_length - _payloadFill) < (end - at)
              ? _length - _payloadFill
              : end - at;
          buffer.setRange(_payloadFill, _payloadFill + take, chunk, at);
          _payloadFill += take;
          at += take;
          if (_payloadFill == _length) {
            _payload = null;
            _payloadFill = 0;
            _finishFrame(buffer);
          }
        }
      }
    }
  }

  void _startFrame(Uint8List b, int at) {
    _length = (b[at] << 16) | (b[at + 1] << 8) | b[at + 2];
    _type = b[at + 3];
    _flags = b[at + 4];
    _stream =
        ((b[at + 5] & 0x7f) << 24) |
        (b[at + 6] << 16) |
        (b[at + 7] << 8) |
        b[at + 8];
    if (_length > maxFrameSize) {
      throw H2Error(
        H2ErrorCode.frameSizeError,
        'frame of $_length bytes, limit $maxFrameSize',
      );
    }
    if (_continuation != 0 &&
        (_type != FrameType.continuation || _stream != _continuation)) {
      throw const H2Error(H2ErrorCode.protocolError, 'expected CONTINUATION');
    }
    _inFrame = true;
    if (_type == FrameType.data) {
      if (_stream == 0) {
        throw const H2Error(H2ErrorCode.protocolError, 'DATA on stream 0');
      }
      listener.onDataStart(_stream, _length);
      _needPadLength = _flags & FrameFlag.padded != 0;
      _dataLeft = _length;
      _padLeft = 0;
      if (_needPadLength && _length == 0) {
        throw const H2Error(
          H2ErrorCode.frameSizeError,
          'padded DATA without pad length',
        );
      }
    }
  }

  int _readData(Uint8List chunk, int at, int end) {
    if (_needPadLength) {
      final pad = chunk[at++];
      _needPadLength = false;
      _dataLeft -= 1;
      if (pad > _dataLeft) {
        throw const H2Error(
          H2ErrorCode.protocolError,
          'padding longer than the frame',
        );
      }
      _dataLeft -= pad;
      _padLeft = pad;
    }
    if (_dataLeft > 0 && at < end) {
      final take = _dataLeft < end - at ? _dataLeft : end - at;
      listener.onDataPiece(
        _stream,
        Uint8List.sublistView(chunk, at, at + take),
      );
      _dataLeft -= take;
      at += take;
    }
    if (_dataLeft == 0 && _padLeft > 0 && at < end) {
      final take = _padLeft < end - at ? _padLeft : end - at;
      _padLeft -= take;
      at += take;
    }
    if (_dataLeft == 0 && _padLeft == 0 && !_needPadLength) _finishData();
    return at;
  }

  void _finishData() {
    _inFrame = false;
    listener.onDataEnd(_stream, _flags & FrameFlag.endStream != 0);
  }

  void _finishFrame(Uint8List p) {
    _inFrame = false;
    final stream = _stream;
    final flags = _flags;
    switch (_type) {
      case FrameType.headers:
        if (stream == 0) {
          throw const H2Error(H2ErrorCode.protocolError, 'HEADERS on stream 0');
        }
        var start = 0;
        var end = p.length;
        if (flags & FrameFlag.padded != 0) {
          if (p.isEmpty) {
            throw const H2Error(
              H2ErrorCode.frameSizeError,
              'padded HEADERS too short',
            );
          }
          final pad = p[0];
          start = 1;
          end -= pad;
        }
        if (flags & FrameFlag.priority != 0) start += 5;
        if (end < start) {
          throw const H2Error(
            H2ErrorCode.protocolError,
            'HEADERS padding too long',
          );
        }
        final endHeaders = flags & FrameFlag.endHeaders != 0;
        _continuation = endHeaders ? 0 : stream;
        _continuationFrames = 0;
        listener.onHeaders(
          stream,
          Uint8List.sublistView(p, start, end),
          flags & FrameFlag.endStream != 0,
          endHeaders,
        );
      case FrameType.continuation:
        if (_continuation == 0 || stream != _continuation) {
          throw const H2Error(
            H2ErrorCode.protocolError,
            'CONTINUATION out of place',
          );
        }
        final endHeaders = flags & FrameFlag.endHeaders != 0;
        if (endHeaders) {
          _continuation = 0;
        } else if (++_continuationFrames > maxContinuationFrames) {
          throw const H2Error(
            H2ErrorCode.enhanceYourCalm,
            'too many CONTINUATION frames',
          );
        }
        listener.onContinuation(stream, p, endHeaders);
      case FrameType.priority:
        if (stream == 0) {
          throw const H2Error(
            H2ErrorCode.protocolError,
            'PRIORITY on stream 0',
          );
        }
        if (p.length != 5) {
          _streamError(
            H2Error(
              H2ErrorCode.frameSizeError,
              'PRIORITY of ${p.length} bytes',
              streamId: stream,
            ),
          );
        }
      case FrameType.rstStream:
        if (stream == 0) {
          throw const H2Error(
            H2ErrorCode.protocolError,
            'RST_STREAM on stream 0',
          );
        }
        if (p.length != 4) {
          throw const H2Error(
            H2ErrorCode.frameSizeError,
            'RST_STREAM not 4 bytes',
          );
        }
        listener.onRstStream(stream, _u32(p, 0));
      case FrameType.settings:
        if (stream != 0) {
          throw const H2Error(
            H2ErrorCode.protocolError,
            'SETTINGS on a stream',
          );
        }
        final ack = flags & FrameFlag.ack != 0;
        if (ack && p.isNotEmpty) {
          throw const H2Error(
            H2ErrorCode.frameSizeError,
            'SETTINGS ACK with a payload',
          );
        }
        if (p.length % 6 != 0) {
          throw const H2Error(
            H2ErrorCode.frameSizeError,
            'SETTINGS not a multiple of 6',
          );
        }
        final settings = <(int, int)>[
          for (var i = 0; i < p.length; i += 6)
            ((p[i] << 8) | p[i + 1], _u32(p, i + 2)),
        ];
        listener.onSettings(ack, settings);
      case FrameType.pushPromise:
        throw const H2Error(
          H2ErrorCode.protocolError,
          'PUSH_PROMISE with push disabled',
        );
      case FrameType.ping:
        if (stream != 0) {
          throw const H2Error(H2ErrorCode.protocolError, 'PING on a stream');
        }
        if (p.length != 8) {
          throw const H2Error(H2ErrorCode.frameSizeError, 'PING not 8 bytes');
        }
        listener.onPing(flags & FrameFlag.ack != 0, p);
      case FrameType.goAway:
        if (stream != 0) {
          throw const H2Error(H2ErrorCode.protocolError, 'GOAWAY on a stream');
        }
        if (p.length < 8) {
          throw const H2Error(H2ErrorCode.frameSizeError, 'GOAWAY too short');
        }
        listener.onGoAway(
          _u32(p, 0) & 0x7fffffff,
          _u32(p, 4),
          Uint8List.sublistView(p, 8),
        );
      case FrameType.windowUpdate:
        if (p.length != 4) {
          throw const H2Error(
            H2ErrorCode.frameSizeError,
            'WINDOW_UPDATE not 4 bytes',
          );
        }
        listener.onWindowUpdate(stream, _u32(p, 0) & 0x7fffffff);
      default:
      // Unknown frame types are ignored (RFC 9113 4.1).
    }
  }

  static int _u32(Uint8List p, int at) =>
      (p[at] << 24) | (p[at + 1] << 16) | (p[at + 2] << 8) | p[at + 3];
}

/// A byte buffer frames are written into, reused between flushes, plus
/// large payloads queued without a copy.
final class FrameWriter {
  /// Creates a writer whose buffer starts at [capacity] bytes.
  FrameWriter({int capacity = 16384}) : _bytes = Uint8List(capacity);

  /// Payloads at least this long are queued as they are, not copied.
  static const zeroCopyFrom = 8192;

  Uint8List _bytes;
  int _length = 0;

  // Where the bytes not yet in a queued range start in _bytes.
  int _open = 0;

  /// Changes whenever buffered bytes leave the buffer, so a position
  /// recorded before ([lastHeaderPos]) is only valid while it is the same.
  int generation = 0;

  /// Where the last frame header written starts in the buffer.
  int lastHeaderPos = -1;

  // Ranges ready to go out, in order, before _bytes[_open, _length): a list
  // and the range of it to send. Large payloads keep their own list (not a
  // view of it), so a socket can write straight from it without a copy.
  // The bytes between them stay in _bytes (ranges of it), not copied.
  // Three parallel lists reused from flush to flush: queuing a range
  // allocates nothing.
  final List<Uint8List?> _lists = [];
  final List<int> _starts = [];
  final List<int> _ends = [];
  int _count = 0;

  /// Whether nothing is waiting to be taken.
  bool get isEmpty => _length == 0 && _count == 0;

  /// Bytes waiting to be taken.
  int get pendingBytes {
    var n = _length - _open;
    for (var i = 0; i < _count; i++) {
      n += _ends[i] - _starts[i];
    }
    return n;
  }

  void _queue(Uint8List list, int start, int end) {
    if (_count < _lists.length) {
      _lists[_count] = list;
      _starts[_count] = start;
      _ends[_count] = end;
    } else {
      _lists.add(list);
      _starts.add(start);
      _ends.add(end);
    }
    _count++;
  }

  // Queues the buffered bytes not yet queued as a range of _bytes.
  void _close() {
    if (_length > _open) {
      _queue(_bytes, _open, _length);
      _open = _length;
    }
  }

  // Empties the writer; the buffer is reused.
  void _reset() {
    for (var i = 0; i < _count; i++) {
      _lists[i] = null;
    }
    _count = 0;
    _length = 0;
    _open = 0;
  }

  /// Everything written so far, in order; the writer is empty after.
  /// When only buffered bytes are waiting, the result is one list.
  List<Uint8List> take() => [
    for (final (bytes, start, end) in takeRanges())
      start == 0 && end == bytes.length
          ? bytes
          : Uint8List.sublistView(bytes, start, end),
  ];

  /// Like [take], as (list, start, end) ranges: large payloads come as
  /// the caller's own list and a range of it, not as views, so
  /// `RawSocket.write(list, start, length)` sends them without a copy
  /// (dart:io copies a view before writing). Buffered bytes are copied
  /// out, so the ranges stay valid while the writer is used again.
  List<(Uint8List, int, int)> takeRanges() {
    generation++;
    _close();
    final out = <(Uint8List, int, int)>[
      for (var i = 0; i < _count; i++) _own(_lists[i]!, _starts[i], _ends[i]),
    ];
    _reset();
    return out;
  }

  // A range that stays valid after the writer is reused: bytes of _bytes
  // are copied, other lists are kept.
  (Uint8List, int, int) _own(Uint8List list, int start, int end) {
    if (!identical(list, _bytes)) return (list, start, end);
    final copy = Uint8List.fromList(Uint8List.sublistView(list, start, end));
    return (copy, 0, copy.length);
  }

  /// Hands everything written so far to [write], in order, as (list,
  /// start, end); [write] returns how many bytes it took. Nothing is
  /// copied or allocated while [write] takes all. When it takes less, it
  /// is not called again and the rest comes back as ranges that stay valid
  /// (as [takeRanges] gives them); else null. The writer is empty after,
  /// also when [write] throws.
  List<(Uint8List, int, int)>? flushTo(
    int Function(Uint8List bytes, int start, int end) write,
  ) {
    generation++;
    _close();
    List<(Uint8List, int, int)>? rest;
    try {
      for (var i = 0; i < _count; i++) {
        final list = _lists[i]!;
        final start = _starts[i];
        final end = _ends[i];
        final n = write(list, start, end);
        if (n < end - start) {
          rest = [
            _own(list, start + n, end),
            for (var j = i + 1; j < _count; j++)
              _own(_lists[j]!, _starts[j], _ends[j]),
          ];
          break;
        }
      }
    } finally {
      _reset();
    }
    return rest;
  }

  void _ensure(int more) {
    final need = _length + more;
    if (need <= _bytes.length) return;
    var size = _bytes.length * 2;
    while (size < need) {
      size *= 2;
    }
    // Queued ranges of the old buffer keep it, so a header there can no
    // longer be changed through [setFlag].
    if (_open > 0) generation++;
    _bytes = Uint8List(size)..setRange(_open, _length, _bytes, _open);
  }

  /// Writes a 9-byte frame header.
  void frameHeader(int length, int type, int flags, int streamId) {
    _ensure(9);
    final b = _bytes;
    final at = _length;
    lastHeaderPos = at;
    b[at] = length >> 16;
    b[at + 1] = length >> 8;
    b[at + 2] = length;
    b[at + 3] = type;
    b[at + 4] = flags;
    b[at + 5] = (streamId >> 24) & 0x7f;
    b[at + 6] = streamId >> 16;
    b[at + 7] = streamId >> 8;
    b[at + 8] = streamId;
    _length = at + 9;
  }

  /// Sets [flag] on the frame header at [pos] (still in the buffer: check
  /// [generation] first).
  void setFlag(int pos, int flag) => _bytes[pos + 4] |= flag;

  /// Writes a 32-bit big-endian value.
  void u32(int value) {
    _ensure(4);
    final b = _bytes;
    final at = _length;
    b[at] = value >> 24;
    b[at + 1] = value >> 16;
    b[at + 2] = value >> 8;
    b[at + 3] = value;
    _length = at + 4;
  }

  /// Writes one byte.
  void byte(int value) {
    _ensure(1);
    _bytes[_length++] = value;
  }

  /// Writes [bytes] from [start] to [end]: copied when short, queued as a
  /// range of the caller's list otherwise (the list must not change until
  /// it is taken).
  void bytes(Uint8List bytes, [int start = 0, int? end]) {
    final stop = end ?? bytes.length;
    final n = stop - start;
    if (n <= 0) return;
    if (n >= zeroCopyFrom) {
      _close();
      _queue(bytes, start, stop);
      return;
    }
    _ensure(n);
    _bytes.setRange(_length, _length + n, bytes, start);
    _length += n;
  }

  /// The connection preface.
  void preface() => bytes(connectionPreface);

  /// A SETTINGS frame with [settings] (identifier, value pairs).
  void settings(List<(int, int)> settings) {
    frameHeader(settings.length * 6, FrameType.settings, 0, 0);
    for (final (id, value) in settings) {
      byte(id >> 8);
      byte(id);
      u32(value);
    }
  }

  /// A SETTINGS ACK.
  void settingsAck() => frameHeader(0, FrameType.settings, FrameFlag.ack, 0);

  /// A PING (or its ACK) with an 8-byte [payload].
  void ping(Uint8List payload, {bool ack = false}) {
    frameHeader(8, FrameType.ping, ack ? FrameFlag.ack : 0, 0);
    bytes(payload, 0, 8);
  }

  /// A WINDOW_UPDATE.
  void windowUpdate(int streamId, int increment) {
    frameHeader(4, FrameType.windowUpdate, 0, streamId);
    u32(increment & 0x7fffffff);
  }

  /// An RST_STREAM.
  void rstStream(int streamId, int errorCode) {
    frameHeader(4, FrameType.rstStream, 0, streamId);
    u32(errorCode);
  }

  /// A GOAWAY.
  void goAway(int lastStreamId, int errorCode, [List<int> debug = const []]) {
    frameHeader(8 + debug.length, FrameType.goAway, 0, 0);
    u32(lastStreamId & 0x7fffffff);
    u32(errorCode);
    for (final b in debug) {
      byte(b);
    }
  }

  /// A header block as HEADERS plus CONTINUATION frames of at most
  /// [maxFrameSize] bytes each.
  void headers(
    int streamId,
    Uint8List block, {
    required bool endStream,
    required int maxFrameSize,
  }) {
    var at = 0;
    var first = true;
    do {
      final n = block.length - at < maxFrameSize
          ? block.length - at
          : maxFrameSize;
      final last = at + n == block.length;
      final flags =
          (last ? FrameFlag.endHeaders : 0) |
          (first && endStream ? FrameFlag.endStream : 0);
      frameHeader(
        n,
        first ? FrameType.headers : FrameType.continuation,
        flags,
        streamId,
      );
      bytes(block, at, at + n);
      at += n;
      first = false;
    } while (at < block.length);
  }
}
