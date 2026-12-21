// The whole speed comparison, compiled ahead of time (profile mode, the
// release compiler with timing hooks) and run on a real device:
//   flutter drive --profile -d <device> --driver=test_driver/perf_driver.dart \
//     --target=integration_test/device_bench_test.dart --dart-define=DEVICE=<name>
// Every library runs in each of 3 rounds, in rotated order, so heat and
// memory state hit them all alike.

import 'dart:convert';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia_comparison/bench/collections.dart' as coll;
import 'package:lucia_comparison/bench/core.dart' as core;
import 'package:lucia_comparison/bloc_cubit_shop.dart';
import 'package:lucia_comparison/bloc_shop.dart';
import 'package:lucia_comparison/getx_shop.dart';
import 'package:lucia_comparison/lucia_shop.dart';
import 'package:lucia_comparison/mobx_shop.dart';
import 'package:lucia_comparison/provider_shop.dart';
import 'package:lucia_comparison/redux_shop.dart';
import 'package:lucia_comparison/riverpod_gen_shop.dart';
import 'package:lucia_comparison/riverpod_shop.dart';
import 'package:lucia_comparison/shared.dart';
import 'package:lucia_comparison/signals_shop.dart';

const device = String.fromEnvironment('DEVICE', defaultValue: 'device');
const rounds = 3;
const adds = 150;

final shops = <String, Widget Function(FakeApi)>{
  'Lucia': LuciaShop.new,
  'Riverpod': RiverpodShop.new,
  'Riverpod gen': RiverpodGenShop.new,
  'BLoC': BlocShop.new,
  'BLoC Cubit': BlocCubitShop.new,
  'GetX': GetxShop.new,
  'Provider': ProviderShop.new,
  'MobX': MobxShop.new,
  'signals': SignalsShop.new,
  'Redux': ReduxShop.new,
};

double median(List<num> values) {
  final sorted = [...values]..sort();
  return sorted.isEmpty ? double.nan : sorted[sorted.length ~/ 2].toDouble();
}

/// Median ns per operation over 5 runs after the same warm-up for all.
Future<int> nsPer(Future<int> Function() run, int ops) async {
  final warm = Stopwatch()..start();
  for (var i = 0; i < 20 && warm.elapsedMilliseconds < 500; i++) {
    await run();
  }
  final times = <int>[];
  for (var i = 0; i < 5; i++) {
    final timer = Stopwatch()..start();
    await run();
    times.add(timer.elapsedMicroseconds);
  }
  return (median(times) * 1000 / ops).round();
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('device comparison ($device)', (tester) async {
    // On a device the real keyboard is used; route enterText to the app.
    tester.binding.testTextInput.register();
    final names = shops.keys.toList();
    final samples = <String, Map<String, List<num>>>{
      for (final n in names) n: {},
    };
    void add(String lib, String key, num value) =>
        samples[lib]!.putIfAbsent(key, () => []).add(value);

    Future<void> frameCost(String lib) async {
      final api = FakeApi();
      await tester.pumpWidget(app(shops[lib]!(api)));
      await tester.enterText(find.byType(EditableText), 'apple');
      // Live frames: real time passes, so wait for the debounced answer.
      final found = find.text('Add apple');
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (found.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      if (found.evaluate().isEmpty) {
        final texts = [
          for (final e in find.byType(Text).evaluate()) (e.widget as Text).data,
        ];
        // ignore: avoid_print
        print(
          'DIAG $lib calls=${api.calls} texts=$texts '
          'field=${find.byType(EditableText).evaluate().length}',
        );
      }
      final button = found.first;
      for (var i = 0; i < 20; i++) {
        await tester.tap(button); // warm-up
        await tester.pump();
      }
      final timings = <FrameTiming>[];
      void collect(List<FrameTiming> t) => timings.addAll(t);
      SchedulerBinding.instance.addTimingsCallback(collect);
      final wall = Stopwatch()..start();
      for (var i = 0; i < adds; i++) {
        await tester.tap(button);
        await tester.pump();
      }
      wall.stop();
      // Timings arrive in batches: keep frames going for a second.
      final flush = DateTime.now().add(const Duration(seconds: 1));
      while (DateTime.now().isBefore(flush)) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      SchedulerBinding.instance.removeTimingsCallback(collect);
      expect(find.text('Cart: ${adds + 20}'), findsOneWidget);
      add(lib, 'us_per_add_wall', wall.elapsedMicroseconds / adds);
      add(
        lib,
        'us_build_median',
        median([for (final t in timings) t.buildDuration.inMicroseconds]),
      );
      add(
        lib,
        'us_raster_median',
        median([for (final t in timings) t.rasterDuration.inMicroseconds]),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
      Get.reset();
    }

    for (var round = 0; round < rounds; round++) {
      final order = [
        for (var i = 0; i < names.length; i++)
          names[(i + round * 3) % names.length],
      ];
      for (final lib in order) {
        await frameCost(lib);
        // The codegen/Cubit variants share Riverpod's/BLoC's engine: they
        // get UI rows only.
        final plain = core.plainRow[lib];
        if (plain == null) continue;
        add(lib, 'ns_plain', await nsPer(plain, core.n));
        final derived = core.derivedRow[lib];
        if (derived != null)
          add(lib, 'ns_derived', await nsPer(derived, core.n));
        add(
          lib,
          'ns_collection',
          await nsPer(coll.collectionRow[lib]!, coll.n),
        );
        if (lib == 'Lucia') {
          add(lib, 'ns_collection_int', await nsPer(coll.luciaInt, coll.n));
          add(lib, 'ns_plain_lean', await nsPer(core.luciaLeanPlain, core.n));
        }
      }
      // Also in the device log, so a dropped USB link loses nothing. One
      // short line per library: Android cuts long log entries.
      for (final MapEntry(key: lib, value: m) in samples.entries) {
        final line = jsonEncode({
          'device': device,
          'round': round,
          'lib': lib,
          'samples': m,
        });
        // ignore: avoid_print
        print('LUCIA_BENCH $line');
      }
    }

    binding.reportData = {
      'out': 'device_$device',
      'device': device,
      'rounds': rounds,
      'samples': samples,
      'median': {
        for (final MapEntry(key: lib, value: m) in samples.entries)
          lib: {for (final e in m.entries) e.key: median(e.value)},
      },
    };
  }, timeout: Timeout.none);
}
