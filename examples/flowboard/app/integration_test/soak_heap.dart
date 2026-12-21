// Test-only VM service client for the soak (dart:io WebSocket + JSON-RPC, no packages).
// Used from the flutter drive host process (test_driver/soak_driver.dart) with the
// VM_SERVICE_URL flutter drive gives it: allocation profiles of the app's isolate
// (instance counts and bytes per class after a full GC). Connecting from inside the app on
// Android was refused (the device-side port is not open to the app once DDS took over).
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io';

class ClassStat {
  ClassStat(this.instances, this.bytes);
  final int instances;
  final int bytes;
}

class HeapProfile {
  HeapProfile(this.heapUsage, this.heapCapacity, this.external, this.classes);
  final int heapUsage, heapCapacity, external;

  /// 'library-file::ClassName' -> current instances / bytes.
  final Map<String, ClassStat> classes;
}

class SoakHeap {
  SoakHeap._(this._ws, this._isolateId);
  final WebSocket _ws;
  String _isolateId;
  int _id = 0;
  final Map<String, Completer<Map<String, Object?>>> _pending = {};

  /// Connects to the VM service at [httpUri] (as flutter drive gives it in VM_SERVICE_URL) and
  /// picks the isolate whose name contains [isolateName].
  static Future<SoakHeap> connectTo(Uri httpUri, {String isolateName = 'main'}) async {
    final path = httpUri.path.endsWith('/') ? httpUri.path : '${httpUri.path}/';
    final ws = await WebSocket.connect(httpUri.replace(scheme: 'ws', path: '${path}ws').toString());
    final heap = SoakHeap._(ws, '');
    heap._listen();
    final vm = await heap._call('getVM', {});
    final isolates = (vm['isolates']! as List).cast<Map<String, Object?>>();
    final pick = isolates.firstWhere((i) => '${i['name']}'.contains(isolateName), orElse: () => isolates.first);
    heap._isolateId = pick['id']! as String;
    print('SOAK_VM connected isolate=${pick['name']} (${isolates.length} isolates)');
    return heap;
  }

  void _listen() => _ws.listen((m) {
    final msg = jsonDecode(m as String) as Map<String, Object?>;
    final c = _pending.remove(msg['id']);
    if (c == null) return;
    if (msg['error'] != null) {
      c.completeError(StateError('${msg['error']}'));
    } else {
      c.complete(msg['result']! as Map<String, Object?>);
    }
  });

  Future<Map<String, Object?>> _call(String method, Map<String, Object?> params) {
    final id = '${_id++}';
    final c = Completer<Map<String, Object?>>();
    _pending[id] = c;
    _ws.add(jsonEncode({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params}));
    return c.future;
  }

  /// Heap used / capacity / external in bytes, without a GC.
  Future<(int, int, int)> usage() async {
    final r = await _call('getMemoryUsage', {'isolateId': _isolateId});
    return (r['heapUsage']! as int, r['heapCapacity']! as int, r['externalUsage']! as int);
  }

  /// Full GC, then every class. Two GCs, the smaller heap figure kept (new-space noise).
  Future<HeapProfile> profile() async {
    HeapProfile? best;
    for (var i = 0; i < 2; i++) {
      final r = await _call('getAllocationProfile', {'isolateId': _isolateId, 'gc': true});
      final mem = r['memoryUsage']! as Map<String, Object?>;
      final classes = <String, ClassStat>{};
      for (final m in (r['members']! as List).cast<Map<String, Object?>>()) {
        final cls = m['class']! as Map<String, Object?>;
        final lib = (cls['library'] as Map<String, Object?>?)?['uri'] as String? ?? '';
        final key = '${lib.split('/').last}::${cls['name']}';
        final prev = classes[key];
        final inst = (m['instancesCurrent'] as int?) ?? 0, bytes = (m['bytesCurrent'] as int?) ?? 0;
        classes[key] = prev == null ? ClassStat(inst, bytes) : ClassStat(prev.instances + inst, prev.bytes + bytes);
      }
      final p = HeapProfile(mem['heapUsage']! as int, mem['heapCapacity']! as int, mem['externalUsage']! as int,
          classes);
      if (best == null || p.heapUsage < best.heapUsage) best = p;
    }
    return best!;
  }

  /// Prints `SOAK_RETAIN` lines: the retaining path of the last [samples] live instances of
  /// every class named [className] (any library).
  Future<void> printRetainers(String className, {int samples = 2}) async {
    final r = await _call('getAllocationProfile', {'isolateId': _isolateId});
    for (final m in (r['members']! as List).cast<Map<String, Object?>>()) {
      final cls = m['class']! as Map<String, Object?>;
      if (cls['name'] != className || ((m['instancesCurrent'] as int?) ?? 0) == 0) continue;
      final inst = await _call('getInstances', {'isolateId': _isolateId, 'objectId': cls['id'], 'limit': 100000});
      final list = (inst['instances']! as List).cast<Map<String, Object?>>();
      print('SOAK_RETAIN $className live=${inst['totalCount']}');
      for (final o in list.skip(list.length > samples ? list.length - samples : 0)) {
        final path = await _call('getRetainingPath', {'isolateId': _isolateId, 'targetId': o['id'], 'limit': 25});
        final steps = <String>[];
        for (final e in (path['elements']! as List).cast<Map<String, Object?>>()) {
          final v = e['value']! as Map<String, Object?>;
          final c = (v['class'] as Map<String, Object?>?)?['name'] ?? v['name'] ?? v['type'];
          final via = e['parentField'] ?? e['parentListIndex'] ?? e['parentMapKey']?.toString().split(',').first;
          steps.add(via == null ? '$c' : '$c.$via');
        }
        print('SOAK_RETAIN   ${path['gcRootType']}: ${steps.join(' <- ')}');
      }
    }
  }

  /// Calls a VM service method on the isolate (e.g. ext.dart.io.clearHttpProfile).
  Future<Map<String, Object?>> call(String method, [Map<String, Object?> params = const {}]) =>
      _call(method, {'isolateId': _isolateId, ...params});

  Future<void> close() => _ws.close();
}

/// Prints `SOAK_HEAP` (totals) and `SOAK_GROW` lines (top [top] classes by byte growth and by
/// instance growth versus [base]).
void printGrowth(String tag, HeapProfile base, HeapProfile now, {int top = 25}) {
  print('SOAK_HEAP $tag heap_kb=${now.heapUsage ~/ 1024} cap_kb=${now.heapCapacity ~/ 1024} '
      'ext_kb=${now.external ~/ 1024} base_heap_kb=${base.heapUsage ~/ 1024} base_ext_kb=${base.external ~/ 1024}');
  final rows = <(String, int, int, int, int)>[];
  for (final e in now.classes.entries) {
    final b = base.classes[e.key];
    rows.add((e.key, b?.instances ?? 0, e.value.instances, b?.bytes ?? 0, e.value.bytes));
  }
  void dump(String by, int Function((String, int, int, int, int)) d) {
    rows.sort((x, y) => d(y).compareTo(d(x)));
    for (final r in rows.take(top)) {
      if (d(r) <= 0) break;
      print('SOAK_GROW $tag by=$by class=${r.$1} inst=${r.$2}->${r.$3} (+${r.$3 - r.$2}) '
          'bytes=${r.$4}->${r.$5} (+${r.$5 - r.$4})');
    }
  }

  dump('bytes', (r) => r.$5 - r.$4);
  dump('inst', (r) => r.$3 - r.$2);
}
