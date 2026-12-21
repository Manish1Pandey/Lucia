// Scale benchmarks (lib/bench/scale.dart). Run ONE library per process:
//
//   flutter test --enable-vmservice test/scale_bench_test.dart \
//       --plain-name 'Lucia: scale memory'
//   flutter test test/scale_bench_test.dart --plain-name 'Lucia: scale ops'
//
// The memory test needs --enable-vmservice: it asks the VM service of its own
// process for the Dart heap size after a forced full GC.
import 'dart:convert';
import 'dart:developer' show Service;
import 'dart:io' show ProcessInfo;
import 'dart:isolate' show Isolate;

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/bench/scale.dart';
// vm_service comes with the Flutter SDK's test tooling (transitive); it is
// only used here, to read the heap, and adds no dependency to the app.
// ignore: depend_on_referenced_packages
import 'package:vm_service/vm_service_io.dart' show vmServiceConnectUri;

/// Keeps objects reachable across a heap snapshot, whatever the optimiser
/// thinks of local liveness.
Object? keep;

/// Times change-one runs this many sets.
const repeats = 10000;

int _value = 0;

double _median(List<double> xs) => (xs.toList()..sort())[xs.length ~/ 2];

void main() {
  for (final MapEntry(key: name, value: make) in scaleRow.entries) {
    test('$name: scale memory', () async {
      final ws = (await Service.getInfo()).serverWebSocketUri;
      if (ws == null) {
        fail('No VM service: run with flutter test --enable-vmservice');
      }
      final vm = await vmServiceConnectUri('$ws');
      final id = Service.getIsolateId(Isolate.current)!;
      // Heap after a full GC. Small RPCs only: a full allocation profile
      // decodes megabytes of JSON in this isolate and would pollute the
      // figure, so it is read separately (and only for the class table).
      Future<int> heap() async {
        await vm.callMethod('_collectAllGarbage', isolateId: id);
        return (await vm.getMemoryUsage(id)).heapUsage!;
      }

      Future<Map<String, (String, int, int)>> classes() async {
        final p = await vm.getAllocationProfile(id);
        return {
          for (final m in p.members!)
            m.classRef!.id!: (
              m.classRef!.name!,
              m.bytesCurrent ?? 0,
              m.instancesCurrent ?? 0,
            ),
        };
      }

      // Warm-up: load and compile the library's create/set/dispose code, so
      // code objects and one-off statics are in the baseline, not the delta.
      final w = make()..create(1000);
      await w.flush();
      w.set(0, 1);
      await w.flush();
      await w.dispose();
      await w.flush();

      // Bytes per slot of a plain list (word size: 4 with compressed
      // pointers, 8 without). Harness lists are subtracted with it.
      final s0 = await heap();
      // A 10x bigger probe so the few KB of RPC noise do not matter.
      keep = List<Object?>.filled(memoryHolders * 10, null);
      final slot = (await heap() - s0) / (memoryHolders * 10);
      keep = null;

      // Taken first so the class table is alive in both heap readings.
      final was = await classes();
      final before = await heap();
      final rss0 = ProcessInfo.currentRss;
      calls = 0;
      final h = make()..create(memoryHolders);
      keep = h;
      await h.flush();
      final after = await heap();
      final rss1 = ProcessInfo.currentRss;

      // The holders still work: one change reaches its listener.
      final expected = h.initialCalls(memoryHolders) + 1;
      h.set(memoryHolders - 1, 1);
      await h.flush();
      final listenerOk = calls == expected;

      // Which classes grew, per holder.
      final now = await classes();
      final grew = <(String, int, int)>[];
      for (final MapEntry(key: cls, value: (name, b1, n1)) in now.entries) {
        final (_, b0, n0) = was[cls] ?? ('', 0, 0);
        if (b1 - b0 > memoryHolders) grew.add((name, b1 - b0, n1 - n0));
      }
      grew.sort((a, b) => b.$2.compareTo(a.$2));

      final raw = (after - before) / memoryHolders;
      final harness = h.harnessLists * slot;
      final result = {
        'holders': memoryHolders,
        'heap_bytes_per_holder_raw': raw,
        'harness_bytes_per_holder': harness,
        'heap_bytes_per_holder': raw - harness,
        'rss_bytes_per_holder': (rss1 - rss0) / memoryHolders,
        'slot_bytes': slot,
        'listener_ok': listenerOk,
        'top_classes': [
          for (final (c, b, n) in grew.take(8))
            {
              'class': c,
              'bytes_per_holder': b / memoryHolders,
              'instances_per_holder': n / memoryHolders,
            },
        ],
      };
      await h.dispose();
      keep = null;
      await vm.dispose();
      // ignore: avoid_print
      print('SCALE_MEM $name ${jsonEncode(result)}');
      expect(listenerOk, isTrue, reason: 'listener calls $calls != $expected');
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('$name: scale ops', () async {
      Future<Map<String, double>> run() async {
        final h = make();
        final t = Stopwatch()..start();
        h.create(opsHolders);
        final create = t.elapsedMicroseconds;
        await h.flush();
        calls = 0;

        // Change one holder among opsHolders.
        const mid = opsHolders ~/ 2;
        t
          ..reset()
          ..start();
        for (var r = 0; r < repeats; r++) {
          h.set(mid, ++_value);
        }
        await h.flush();
        final one = t.elapsedMicroseconds;

        // Change every holder once.
        t
          ..reset()
          ..start();
        for (var i = 0; i < opsHolders; i++) {
          h.set(i, ++_value);
        }
        await h.flush();
        final all = t.elapsedMicroseconds;
        final okMany = calls == repeats + opsHolders;

        t
          ..reset()
          ..start();
        await h.dispose();
        await h.flush();
        final disposed = t.elapsedMicroseconds;

        // The same change-one loop with a population of 1: if change-one is
        // O(1) the two figures match.
        final single = make()..create(1);
        await single.flush();
        calls = 0;
        t
          ..reset()
          ..start();
        for (var r = 0; r < repeats; r++) {
          single.set(0, ++_value);
        }
        await single.flush();
        final oneAlone = t.elapsedMicroseconds;
        final okOne = calls == repeats;
        await single.dispose();
        await single.flush();

        if (!okMany || !okOne) {
          throw StateError('listener calls wrong: $okMany $okOne');
        }
        return {
          'create_ns_per_holder': create * 1000 / opsHolders,
          'change_one_ns': one * 1000 / repeats,
          'change_one_alone_ns': oneAlone * 1000 / repeats,
          'change_all_ns_per_holder': all * 1000 / opsHolders,
          'dispose_ns_per_holder': disposed * 1000 / opsHolders,
        };
      }

      // Warm-up, the same rule for every library: 20 runs or 0.5 s,
      // whichever comes first, so the JIT has compiled the hot path.
      final warm = Stopwatch()..start();
      for (var i = 0; i < 20 && warm.elapsedMilliseconds < 500; i++) {
        await run();
      }
      final runs = [for (var i = 0; i < 5; i++) await run()];
      final result = {
        'holders': opsHolders,
        for (final k in runs.first.keys)
          k: _median([for (final r in runs) r[k]!]),
      };
      // ignore: avoid_print
      print('SCALE_OPS $name ${jsonEncode(result)}');
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
