import 'dart:convert';
import 'dart:typed_data';

import 'package:lucia/lucia.dart' show ReportableError;

/// gRPC status codes (FR-GRPC-06), the same values as `package:grpc`'s
/// `StatusCode`.
abstract final class StatusCode {
  /// Not an error.
  static const ok = 0;

  /// The call was cancelled, usually by the caller.
  static const cancelled = 1;

  /// Unknown error (also: a server error without a status).
  static const unknown = 2;

  /// The client sent an invalid argument.
  static const invalidArgument = 3;

  /// The deadline passed before the call finished.
  static const deadlineExceeded = 4;

  /// Something requested was not found.
  static const notFound = 5;

  /// Something the client tried to create already exists.
  static const alreadyExists = 6;

  /// The caller may not do this.
  static const permissionDenied = 7;

  /// A resource ran out (quota, message size, ...).
  static const resourceExhausted = 8;

  /// The system is not in a state that allows this.
  static const failedPrecondition = 9;

  /// The operation was aborted (concurrency conflict, ...).
  static const aborted = 10;

  /// Past the valid range.
  static const outOfRange = 11;

  /// Not implemented or not supported.
  static const unimplemented = 12;

  /// An internal error: something broke an invariant.
  static const internal = 13;

  /// The service cannot be reached now; usually safe to retry.
  static const unavailable = 14;

  /// Data was lost or corrupted.
  static const dataLoss = 15;

  /// The caller has no valid credentials.
  static const unauthenticated = 16;

  static const _names = [
    'OK',
    'CANCELLED',
    'UNKNOWN',
    'INVALID_ARGUMENT',
    'DEADLINE_EXCEEDED',
    'NOT_FOUND',
    'ALREADY_EXISTS',
    'PERMISSION_DENIED',
    'RESOURCE_EXHAUSTED',
    'FAILED_PRECONDITION',
    'ABORTED',
    'OUT_OF_RANGE',
    'UNIMPLEMENTED',
    'INTERNAL',
    'UNAVAILABLE',
    'DATA_LOSS',
    'UNAUTHENTICATED',
  ];

  /// The canonical name of [code], such as `UNAVAILABLE`.
  static String name(int code) =>
      code >= 0 && code < _names.length ? _names[code] : 'CODE_$code';

  /// The status for an HTTP response without `grpc-status` (gRPC's
  /// http-grpc-status-mapping).
  static int fromHttpStatus(int status) => switch (status) {
    200 => unknown,
    400 => internal,
    401 => unauthenticated,
    403 => permissionDenied,
    404 => unimplemented,
    429 || 502 || 503 || 504 => unavailable,
    _ => unknown,
  };
}

/// One entry of `google.rpc.Status.details`: a protobuf `Any`. Decode
/// [value] with the generated class [typeUrl] names, for example
/// `ErrorInfo.fromBuffer(detail.value)`.
final class GrpcStatusDetail {
  /// Creates a detail.
  const GrpcStatusDetail(this.typeUrl, this.value);

  /// The type URL, such as `type.googleapis.com/google.rpc.ErrorInfo`.
  final String typeUrl;

  /// The message bytes.
  final Uint8List value;

  /// The type name: [typeUrl] after its last `/`.
  String get typeName => typeUrl.substring(typeUrl.lastIndexOf('/') + 1);

  @override
  String toString() => 'GrpcStatusDetail($typeName, ${value.length} bytes)';
}

/// Why a gRPC call failed (FR-GRPC-06). Switch on [code]:
///
/// ```dart
/// try {
///   await client.getUser(request);
/// } on GrpcError catch (e) {
///   if (e.code != StatusCode.notFound) rethrow;
///   ...
/// }
/// ```
final class GrpcError implements Exception, ReportableError {
  /// Creates an error with [code] ([StatusCode]) and [message].
  GrpcError(this.code, [this.message])
    : details = null,
      trailers = const {},
      cause = null,
      unprocessed = false;

  /// An error with the server's status [details] (`grpc-status-details-bin`)
  /// and [trailers], or the [cause] behind it.
  GrpcError.full(
    this.code,
    this.message, {
    this.details,
    this.trailers = const {},
    this.cause,
  }) : unprocessed = false;

  /// An error for a call the server never processed (FR-GRPC-09): a
  /// refused stream, a stream above a GOAWAY's last id, or a connection lost
  /// before the request went out. Such a call is safe to send again,
  /// whatever the method.
  GrpcError.unprocessed(String this.message, {this.cause})
    : code = StatusCode.unavailable,
      details = null,
      trailers = const {},
      unprocessed = true;

  /// The status code ([StatusCode]).
  final int code;

  /// The server's `grpc-message` (percent-decoded), or the client's reason.
  final String? message;

  /// The raw `grpc-status-details-bin` bytes: a serialized
  /// `google.rpc.Status`. See [statusDetails].
  final Uint8List? details;

  /// The response trailers (or the Trailers-Only headers); empty when the
  /// failure was on this side.
  final Map<String, String> trailers;

  /// The error behind this one (a socket error, a decoding error, ...).
  final Object? cause;

  /// Whether the server never processed the call (see
  /// [GrpcError.unprocessed]).
  final bool unprocessed;

  /// The name of [code], such as `UNAVAILABLE`.
  String get codeName => StatusCode.name(code);

  /// The `details` of the `google.rpc.Status` in [details], each a type URL
  /// plus message bytes; empty when there are none or they do not parse.
  List<GrpcStatusDetail> get statusDetails {
    final bytes = details;
    if (bytes == null || bytes.isEmpty) return const [];
    try {
      return parseStatusDetails(bytes);
    } on FormatException {
      return const [];
    }
  }

  /// `unknown`, `internal`, `unimplemented` and `dataLoss` point at a bug
  /// (crash report); the rest (unavailable, deadline, cancelled, invalid
  /// argument, not found, ...) are expected and logged as warnings.
  @override
  bool get isBug =>
      code == StatusCode.unknown ||
      code == StatusCode.internal ||
      code == StatusCode.unimplemented ||
      code == StatusCode.dataLoss;

  @override
  String toString() =>
      'GrpcError($codeName${message == null || message!.isEmpty ? '' : ': $message'})';
}

/// The `details` field (3) of a serialized `google.rpc.Status`, each a
/// `google.protobuf.Any` (type_url = 1, value = 2). Throws
/// [FormatException] on broken input.
List<GrpcStatusDetail> parseStatusDetails(Uint8List bytes) {
  final out = <GrpcStatusDetail>[];
  final reader = _ProtoReader(bytes, 0, bytes.length);
  while (!reader.done) {
    final tag = reader.varint();
    final field = tag >> 3;
    final wire = tag & 7;
    if (field == 3 && wire == 2) {
      final length = reader.varint();
      final start = reader.take(length);
      final any = _ProtoReader(bytes, start, start + length);
      var typeUrl = '';
      var value = Uint8List(0);
      while (!any.done) {
        final t = any.varint();
        if ((t >> 3) == 1 && (t & 7) == 2) {
          final n = any.varint();
          final s = any.take(n);
          typeUrl = utf8.decode(Uint8List.sublistView(bytes, s, s + n));
        } else if ((t >> 3) == 2 && (t & 7) == 2) {
          final n = any.varint();
          final s = any.take(n);
          value = Uint8List.fromList(Uint8List.sublistView(bytes, s, s + n));
        } else {
          any.skip(t & 7);
        }
      }
      out.add(GrpcStatusDetail(typeUrl, value));
    } else {
      reader.skip(wire);
    }
  }
  return out;
}

final class _ProtoReader {
  _ProtoReader(this.bytes, this.at, this.end);
  final Uint8List bytes;
  int at;
  final int end;

  bool get done => at >= end;

  int varint() {
    var value = 0;
    var shift = 0;
    while (true) {
      if (at >= end) throw const FormatException('varint cut off');
      final b = bytes[at++];
      value |= (b & 0x7f) << shift;
      if (b & 0x80 == 0) return value;
      shift += 7;
      if (shift > 63) throw const FormatException('varint too long');
    }
  }

  int take(int n) {
    if (n < 0 || n > end - at) throw const FormatException('field cut off');
    final start = at;
    at += n;
    return start;
  }

  void skip(int wire) {
    switch (wire) {
      case 0:
        varint();
      case 1:
        take(8);
      case 2:
        take(varint());
      case 5:
        take(4);
      default:
        throw FormatException('wire type $wire');
    }
  }
}

/// Percent-encodes [message] for `grpc-message` (gRPC's HTTP/2 spec).
String encodeGrpcMessage(String message) {
  final bytes = utf8.encode(message);
  final out = StringBuffer();
  for (final b in bytes) {
    if (b >= 0x20 && b <= 0x7e && b != 0x25) {
      out.writeCharCode(b);
    } else {
      out
        ..write('%')
        ..write(b.toRadixString(16).toUpperCase().padLeft(2, '0'));
    }
  }
  return out.toString();
}

/// Decodes a percent-encoded `grpc-message`; bad escapes stay as they are.
String decodeGrpcMessage(String value) {
  if (!value.contains('%')) return value;
  final bytes = <int>[];
  for (var i = 0; i < value.length; i++) {
    final c = value.codeUnitAt(i);
    if (c == 0x25 && i + 2 < value.length) {
      final hi = _hexDigit(value.codeUnitAt(i + 1));
      final lo = _hexDigit(value.codeUnitAt(i + 2));
      if (hi >= 0 && lo >= 0) {
        bytes.add(hi << 4 | lo);
        i += 2;
        continue;
      }
    }
    bytes.add(c & 0xff);
  }
  return utf8.decode(bytes, allowMalformed: true);
}

// The value of an ASCII hex digit, or -1.
int _hexDigit(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x41 && c <= 0x46) return c - 0x37;
  if (c >= 0x61 && c <= 0x66) return c - 0x57;
  return -1;
}

/// Decodes a `-bin` metadata value (base64, padding optional).
Uint8List decodeBinaryHeader(String value) {
  var v = value.trim();
  final rest = v.length % 4;
  if (rest == 2) {
    v = '$v==';
  } else if (rest == 3) {
    v = '$v=';
  }
  return base64.decode(v);
}
