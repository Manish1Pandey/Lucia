// Host side of integration_test/soak_test.dart (flutter drive needs a driver; the soak runs ~1 h).
// It also watches the app's Dart heap through the VM service flutter drive hands it
// (VM_SERVICE_URL): `SOAK_VM` every minute (heap used, capacity, external), and a full-GC
// allocation profile at SOAK_BASE_MIN (default 4) and then every SOAK_EVERY_MIN (default 8)
// minutes, printing the classes that grew most since the first one (`SOAK_HEAP` / `SOAK_GROW`)
// and the retaining paths of the classes named in SOAK_RETAIN (comma list, `SOAK_RETAIN`).
// Every SOAK_PROC_EVERY_MIN (default 2) minutes it also prints the VM's process memory breakdown
// (`SOAK_PROC`, getProcessMemoryUsage) and the engine's raster cache estimate (`SOAK_RASTER`).
// SOAK_CLEAR_HTTP_PROFILE=true (default) clears dart:io's HTTP profile every minute: non-product
// builds keep a record of every HttpClient request until a tool clears it (HttpProfiler._profile).
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

import '../integration_test/soak_heap.dart';

Future<void> main() async {
  unawaited(_watchHeap());
  await integrationDriver(timeout: const Duration(minutes: 150));
}

Future<void> _watchHeap() async {
  final url = Platform.environment['VM_SERVICE_URL'];
  if (url == null) return print('SOAK_VM no VM_SERVICE_URL');
  final env = Platform.environment;
  final baseMin = int.tryParse(env['SOAK_BASE_MIN'] ?? '') ?? 4;
  final everyMin = int.tryParse(env['SOAK_EVERY_MIN'] ?? '') ?? 8;
  final retain = (env['SOAK_RETAIN'] ?? '').split(',').where((s) => s.isNotEmpty).toList();
  final clearHttp = env['SOAK_CLEAR_HTTP_PROFILE'] != 'false';
  final procEvery = int.tryParse(env['SOAK_PROC_EVERY_MIN'] ?? '') ?? 2;
  print('SOAK_VM base_min=$baseMin every_min=$everyMin clear_http_profile=$clearHttp retain=$retain');
  try {
    final heap = await SoakHeap.connectTo(Uri.parse(url));
    HeapProfile? base;
    for (var min = 1; ; min++) {
      await Future<void>.delayed(const Duration(minutes: 1));
      if (clearHttp) await heap.call('ext.dart.io.clearHttpProfile');
      final (used, cap, ext) = await heap.usage();
      print('SOAK_VM min=$min heap_kb=${used ~/ 1024} cap_kb=${cap ~/ 1024} ext_kb=${ext ~/ 1024}');
      if (procEvery > 0 && min % procEvery == 0) {
        await _try(() => heap.printProcessMemory('min=$min'));
        await _try(() => heap.printRasterCache('min=$min'));
      }
      if (min == baseMin) {
        base = await heap.profile();
        print('SOAK_HEAP min=$min baseline heap_kb=${base.heapUsage ~/ 1024} cap_kb=${base.heapCapacity ~/ 1024} '
            'ext_kb=${base.external ~/ 1024} classes=${base.classes.length}');
      } else if (base != null && (min - baseMin) % everyMin == 0) {
        printGrowth('min=$min', base, await heap.profile());
        for (final c in retain) {
          await heap.printRetainers(c);
        }
      }
    }
  } on Object catch (e) {
    print('SOAK_VM stopped: $e');
  }
}

/// One optional probe failing (an RPC this engine/VM lacks) must not stop the heap watch.
Future<void> _try(Future<void> Function() probe) async {
  try {
    await probe();
  } on Object catch (e) {
    print('SOAK_PROC probe failed: $e');
  }
}
