// Tiny VM service client (dart:io WebSocket + JSON-RPC, no packages) for leak checks.
// Needs `flutter test --enable-vmservice`.
import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:isolate';

class HeapSnapshot {
  HeapSnapshot(this.heapUsage, this.external, this.instances, [this.bytes = const {}]);
  final int heapUsage;
  final int external;

  /// instancesCurrent by 'library-uri::ClassName', only for the libraries asked for.
  final Map<String, int> instances;

  /// bytesCurrent by class for every class (all libraries), for finding what grows.
  final Map<String, int> bytes;
}

class VmHeap {
  VmHeap._(this._ws, this._isolateId);
  final WebSocket _ws;
  final String _isolateId;
  int _id = 0;
  final Map<String, Completer<Map<String, Object?>>> _pending = {};

  static Future<VmHeap> connect() async {
    final info = await Service.getInfo();
    final uri = info.serverWebSocketUri;
    if (uri == null) {
      throw StateError('VM service is off: run flutter test with --enable-vmservice');
    }
    final ws = await WebSocket.connect(uri.toString());
    final heap = VmHeap._(ws, Service.getIsolateId(Isolate.current)!);
    ws.listen((m) {
      final msg = jsonDecode(m as String) as Map<String, Object?>;
      final c = heap._pending.remove(msg['id']);
      if (c == null) return;
      if (msg['error'] != null) {
        c.completeError(StateError('${msg['error']}'));
      } else {
        c.complete(msg['result']! as Map<String, Object?>);
      }
    });
    return heap;
  }

  Future<Map<String, Object?>> _call(String method, Map<String, Object?> params) {
    final id = '${_id++}';
    final c = Completer<Map<String, Object?>>();
    _pending[id] = c;
    _ws.add(jsonEncode({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params}));
    return c.future;
  }

  /// Forces a full GC (getAllocationProfile gc: true) and returns heap use and instance counts
  /// of classes whose library URI starts with one of [libraryPrefixes].
  /// Heap use varies by tens of MB between two back-to-back GC'd profiles (new-space), so the
  /// smallest of [tries] profiles is used; instance counts are from the last one.
  Future<HeapSnapshot> snapshot(List<String> libraryPrefixes, {int tries = 3}) async {
    HeapSnapshot? best;
    for (var i = 0; i < tries; i++) {
      final s = await _snapshotOnce(libraryPrefixes);
      best = best == null || s.heapUsage < best.heapUsage
          ? s
          : HeapSnapshot(best.heapUsage, best.external, s.instances, s.bytes);
    }
    return best!;
  }

  Future<HeapSnapshot> _snapshotOnce(List<String> libraryPrefixes) async {
    final r = await _call('getAllocationProfile', {'isolateId': _isolateId, 'gc': true});
    final mem = r['memoryUsage']! as Map<String, Object?>;
    final out = <String, int>{};
    final bytes = <String, int>{};
    for (final m in (r['members']! as List).cast<Map<String, Object?>>()) {
      final cls = m['class']! as Map<String, Object?>;
      final lib = (cls['library'] as Map<String, Object?>?)?['uri'] as String? ?? '';
      final key = '${lib.split('/').last}::${cls['name']}';
      bytes[key] = (m['bytesCurrent'] as int?) ?? 0;
      if (!libraryPrefixes.any(lib.startsWith)) continue;
      out[key] = (m['instancesCurrent'] as int?) ?? 0;
    }
    return HeapSnapshot(mem['heapUsage']! as int, mem['externalUsage']! as int, out, bytes);
  }

  /// Raw `getAllocationProfile` (members carry accumulatedSize / instancesAccumulated since the
  /// last reset, and bytesCurrent / instancesCurrent).
  Future<Map<String, Object?>> allocationProfile({bool reset = false, bool gc = false}) =>
      _call('getAllocationProfile', {'isolateId': _isolateId, if (reset) 'reset': true, if (gc) 'gc': true});

  Future<void> close() => _ws.close();
}
