import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:math' show min;
import 'dart:typed_data';

import 'json_fast.dart';

final Converter<List<int>, Object?> _sdk = utf8.decoder.fuse(
  const JsonDecoder(),
);

/// Decodes a whole UTF-8 JSON body: Lucia's one-pass decoder on the VM
/// (the same values, faster), the SDK's for anything it hands back.
Object? decodeUtf8Json(Uint8List bytes) {
  final value = fastJsonDecode(bytes);
  return identical(value, jsonFallback) ? _sdk.convert(bytes) : value;
}

/// A reader that decodes a JSON array body element by element (see
/// [JsonElementReader]); null where there is none (the web).
JsonElementReader? jsonElementReader(
  int length,
  void Function(Object? element) onElement,
) => JsonElementReader(length, onElement);

/// Bodies from this size up may be decoded on several cores.
const _parallelFrom = 1 << 20;

/// Each worker takes at least this many bytes.
const _perWorker = 512 * 1024;

/// At most this many helper isolates per body.
const _maxHelpers = 3;

/// How far past its share a slice may look for a place to end.
const _searchWindow = 64 * 1024;

/// Decodes a large body that is a JSON array of objects or arrays on
/// several cores, or returns null when [bytes] is small, not such an
/// array, or the machine has one core (then use [decodeUtf8Json]).
///
/// The array is cut at commas between its elements into slices; helper
/// isolates decode all but the last (each with [fastJsonDecodeElements])
/// while this isolate decodes the last, and the helpers hand their lists
/// back without a copy (`Isolate.exit`). Helpers are started ahead of time
/// (see [_spares]) and get their slice as `TransferableTypedData` (one
/// copy, none on arrival). Only the decoded values move
/// between isolates; the caller's own code (`fromJson`) runs here as
/// before.
///
/// A cut is only a guess (a comma inside a string looks the same), so it
/// is checked: the first slice starts right after the `[`, and when it
/// decodes to the end as whole values the comma after it is truly between
/// elements, so the next slice starts right too; and so on. If any slice
/// does not decode, the whole body is decoded again by [decodeUtf8Json],
/// which gives the same value or the SDK's own error.
Future<Object?>? decodeUtf8JsonInParallel(Uint8List bytes) {
  final length = bytes.length;
  if (length < _parallelFrom) return null;
  final helpers = min(
    min(_maxHelpers, Platform.numberOfProcessors - 1),
    length ~/ _perWorker - 1,
  );
  if (helpers < 1) return null;
  var first = 0;
  while (first < length && _isSpace(bytes[first])) {
    first++;
  }
  var last = length - 1;
  while (last > first && _isSpace(bytes[last])) {
    last--;
  }
  if (first >= last || bytes[first] != 0x5b || bytes[last] != 0x5d) {
    return null;
  }
  final start = first + 1;
  final step = (last - start) ~/ (helpers + 1);
  final cuts = <int>[start - 1];
  for (var k = 1; k <= helpers; k++) {
    final cut = _cut(bytes, start + step * k, last);
    if (cut > cuts.last) cuts.add(cut);
  }
  if (cuts.length < 2) return null;
  cuts.add(last);
  final parts = <Future<Object?>>[];
  for (var k = 0; k < cuts.length - 2; k++) {
    parts.add(_onSpare(bytes, cuts[k] + 1, cuts[k + 1]));
  }
  final mine = _elements(
    Uint8List.sublistView(bytes, cuts[cuts.length - 2] + 1, last),
  );
  return Future.wait(parts).then(
    (lists) {
      if (mine == null) return decodeUtf8Json(bytes);
      final all = <dynamic>[];
      for (final list in lists) {
        if (list == null) return decodeUtf8Json(bytes);
        all.addAll(list as List);
      }
      return all..addAll(mine);
    },
    // A helper that could not start (out of memory, say): decode here.
    onError: (Object _) => decodeUtf8Json(bytes),
  );
}

/// [fastJsonDecodeElements] of [bytes], or null where it hands back
/// [jsonFallback]. A helper isolate has its own [jsonFallback] (top-level
/// values are per isolate), so a helper reports a failed slice as null.
List<dynamic>? _elements(Uint8List bytes) {
  final value = fastJsonDecodeElements(bytes);
  return identical(value, jsonFallback) ? null : value! as List<dynamic>;
}

/// Helper isolates started ahead of the next large body, each waiting for
/// one slice; one that has decoded its slice hands the list back with
/// `Isolate.exit` (no copy) and ends, and a new one is started in its
/// place. An idle helper keeps no port of this isolate open, so it never
/// keeps the program running.
final List<Future<SendPort>> _spares = [];

Future<Object?> _onSpare(Uint8List bytes, int from, int to) async {
  final spare = _spares.isNotEmpty ? _spares.removeLast() : _spawnSpare();
  final jobs = await spare;
  final slice = TransferableTypedData.fromList([
    Uint8List.sublistView(bytes, from, to),
  ]);
  final reply = RawReceivePort();
  final done = Completer<Object?>();
  reply.handler = (Object? message) {
    reply.close();
    done.complete(message);
  };
  jobs.send([slice, reply.sendPort]);
  _refill();
  return done.future;
}

void _refill() {
  while (_spares.length < _helperCount) {
    _spares.add(_spawnSpare()..ignore());
  }
}

int get _helperCount =>
    min(_maxHelpers, Platform.numberOfProcessors - 1);

Future<SendPort> _spawnSpare() {
  final port = RawReceivePort();
  final ready = Completer<SendPort>();
  port.handler = (Object? message) {
    port.close();
    ready.complete(message! as SendPort);
  };
  Isolate.spawn(_spareMain, port.sendPort).then<void>(
    (_) {},
    onError: (Object e, StackTrace s) {
      port.close();
      ready.completeError(e, s);
    },
  );
  return ready.future;
}

void _spareMain(SendPort ready) {
  final jobs = RawReceivePort();
  jobs.handler = (Object? message) {
    final job = message! as List<Object?>;
    final slice = job[0]! as TransferableTypedData;
    Isolate.exit(
      job[1]! as SendPort,
      _elements(slice.materialize().asUint8List()),
    );
  };
  ready.send(jobs.sendPort);
}

bool _isSpace(int c) => c == 0x20 || c == 0x0a || c == 0x0d || c == 0x09;

/// The first comma at or after [from] (within [_searchWindow], before
/// [end]) that looks like one between two elements: `}` or `]` before it
/// and `{` or `[` after it, spaces aside; or -1.
int _cut(Uint8List b, int from, int end) {
  final stop = min(end, from + _searchWindow);
  for (var i = from; i < stop; i++) {
    if (b[i] != 0x2c) continue;
    var j = i - 1;
    while (j > 0 && _isSpace(b[j])) {
      j--;
    }
    final before = b[j];
    if (before != 0x7d && before != 0x5d) continue;
    var k = i + 1;
    while (k < end && _isSpace(b[k])) {
      k++;
    }
    if (k >= end) return -1;
    final after = b[k];
    if (after == 0x7b || after == 0x5b) return i;
  }
  return -1;
}
