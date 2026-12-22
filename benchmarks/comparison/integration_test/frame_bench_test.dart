// Frame cost of one cart add, on a device in profile mode, made fair:
//   flutter drive --profile -d <device> --driver=test_driver/perf_driver.dart \
//     --target=integration_test/frame_bench_test.dart \
//     --dart-define=DEVICE=<name> [--dart-define=ROUNDS=20]
//
// Differences from device_bench_test.dart (which also runs the micro rows):
// - only the frame rows, so a round is short and many rounds fit;
// - the order follows a Williams balanced Latin square: with ROUNDS a
//   multiple of the library count every library runs in every position,
//   and right after every other library, equally often (the first runs of
//   a session were measured ~35% faster on the emulator, whoever ran
//   there, and the previous run's garbage lands in the next run);
// - only the frames of the adds are kept (matched by engine frame number),
//   not the idle frames pumped afterwards to flush the timing batches;
// - widget builds per add are counted for every library.

import 'dart:convert';
import 'dart:ui' show FrameTiming, PlatformDispatcher;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia_comparison/bloc_cubit_shop.dart';
import 'package:lucia_comparison/bloc_shop.dart';
import 'package:lucia_comparison/getx_shop.dart';
import 'package:lucia_comparison/lucia_shop.dart';
import 'package:lucia_comparison/mobx_shop.dart';
import 'package:lucia_comparison/more/plain_shop.dart';
import 'package:lucia_comparison/provider_shop.dart';
import 'package:lucia_comparison/redux_shop.dart';
import 'package:lucia_comparison/riverpod_gen_shop.dart';
import 'package:lucia_comparison/riverpod_shop.dart';
import 'package:lucia_comparison/shared.dart';
import 'package:lucia_comparison/signals_shop.dart';

const device = String.fromEnvironment('DEVICE', defaultValue: 'device');
const rounds = int.fromEnvironment('ROUNDS', defaultValue: 20);
const adds = 150;

/// --dart-define=BASELINE=true adds the no-library shop (ValueNotifier +
/// ValueListenableBuilder, lib/more/plain_shop.dart) as an 11th contender,
/// to measure the floor. Use ROUNDS a multiple of 11 then.
const baseline = bool.fromEnvironment('BASELINE');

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
  if (baseline) 'No library': PlainShop.new,
};

double median(List<num> values) {
  final sorted = [...values]..sort();
  return sorted.isEmpty ? double.nan : sorted[sorted.length ~/ 2].toDouble();
}

double pct(List<num> values, double p) {
  final sorted = [...values]..sort();
  if (sorted.isEmpty) return double.nan;
  return sorted[((sorted.length - 1) * p).round()].toDouble();
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('frame comparison ($device)', (tester) async {
    tester.binding.testTextInput.register();
    final names = shops.keys.toList();
    final samples = <String, Map<String, List<num>>>{
      for (final n in names) n: {},
    };
    // Every kept add frame of every round, per library.
    final allBuild = <String, List<int>>{for (final n in names) n: []};
    final allRaster = <String, List<int>>{for (final n in names) n: []};
    void add(String lib, String key, num value) =>
        samples[lib]!.putIfAbsent(key, () => []).add(value);

    Future<void> frameCost(String lib, int position) async {
      final api = FakeApi();
      await tester.pumpWidget(app(shops[lib]!(api)));
      await tester.enterText(find.byType(EditableText), 'apple');
      final found = find.text('Add apple');
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (found.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final button = found.first;
      for (var i = 0; i < 20; i++) {
        await tester.tap(button); // warm-up
        await tester.pump();
      }
      final timings = <FrameTiming>[];
      void collect(List<FrameTiming> t) => timings.addAll(t);
      SchedulerBinding.instance.addTimingsCallback(collect);
      final addFrames = <int>{};
      Builds.reset();
      final wall = Stopwatch()..start();
      for (var i = 0; i < adds; i++) {
        await tester.tap(button);
        await tester.pump();
        addFrames.add(PlatformDispatcher.instance.frameData.frameNumber);
      }
      wall.stop();
      final builds = {...Builds.counts};
      final flush = DateTime.now().add(const Duration(seconds: 1));
      while (DateTime.now().isBefore(flush)) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      SchedulerBinding.instance.removeTimingsCallback(collect);
      expect(find.text('Cart: ${adds + 20}'), findsOneWidget);
      final kept = [
        for (final t in timings)
          if (addFrames.contains(t.frameNumber)) t,
      ];
      final build = [for (final t in kept) t.buildDuration.inMicroseconds];
      final raster = [for (final t in kept) t.rasterDuration.inMicroseconds];
      allBuild[lib]!.addAll(build);
      allRaster[lib]!.addAll(raster);
      add(lib, 'us_per_add_wall', wall.elapsedMicroseconds / adds);
      add(lib, 'us_build_median', median(build));
      add(lib, 'us_raster_median', median(raster));
      add(lib, 'frames_kept', kept.length);
      add(lib, 'frames_seen', timings.length);
      add(lib, 'position', position);
      add(
        lib,
        'builds_per_add',
        builds.values.fold<int>(0, (a, b) => a + b) / adds,
      );
      // ignore: avoid_print
      print(
        'FRAMEROUND ${jsonEncode({'lib': lib, 'pos': position, 'build': median(build), 'raster': median(raster), 'wall': (wall.elapsedMicroseconds / adds).round(), 'kept': kept.length, 'seen': timings.length, 'builds': builds})}',
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1500));
      Get.reset();
    }

    // Williams balanced Latin square: over every 10 rounds each library
    // runs once in each position AND directly after each other library
    // exactly once. (Rotating the start alone kept the same neighbours, so
    // one library always ran right after the same other one.)
    final n = names.length;
    final base = <int>[0];
    for (var k = 1; base.length < n; k++) {
      base.add(k);
      if (base.length < n) base.add(n - k);
    }
    for (var round = 0; round < rounds; round++) {
      final order = [for (final b in base) names[(b + round) % n]];
      for (var p = 0; p < order.length; p++) {
        await frameCost(order[p], p);
      }
    }

    Map<String, num> summary(List<num> v) => {
      'min': v.reduce((a, b) => a < b ? a : b),
      'median': median(v),
      'max': v.reduce((a, b) => a > b ? a : b),
    };
    final result = {
      for (final lib in names)
        lib: {
          'build_round_medians': summary(samples[lib]!['us_build_median']!),
          'raster_round_medians': summary(samples[lib]!['us_raster_median']!),
          'wall_per_add': summary(samples[lib]!['us_per_add_wall']!),
          'build_all_frames': {
            'p10': pct(allBuild[lib]!, .1),
            'median': median(allBuild[lib]!),
            'p90': pct(allBuild[lib]!, .9),
            'n': allBuild[lib]!.length,
          },
          'raster_all_frames': {
            'p10': pct(allRaster[lib]!, .1),
            'median': median(allRaster[lib]!),
            'p90': pct(allRaster[lib]!, .9),
          },
          'builds_per_add': median(samples[lib]!['builds_per_add']!),
        },
    };
    for (final e in result.entries) {
      // ignore: avoid_print
      print('FRAMESUM ${jsonEncode({'lib': e.key, ...e.value})}');
    }
    binding.reportData = {
      'out': 'frame_$device',
      'device': device,
      'rounds': rounds,
      'samples': samples,
      'summary': result,
    };
  }, timeout: Timeout.none);
}
