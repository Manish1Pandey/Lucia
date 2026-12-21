// Where the time of one cart-add frame goes, per library, on a device in
// profile mode (diagnosis for scorecard row 12, not a scored row):
//   flutter drive --profile -d <device> --driver=test_driver/perf_driver.dart \
//     --target=integration_test/frame_probe_test.dart
// Per run, two passes of 150 adds:
//  1. Dart-side frame time with no profiling on: from the frame's first
//     callback (begin frame) to its post-frame callback.
//  2. Flutter's timeline blocks (`debugProfileBuildsEnabled`, BUILD, LAYOUT,
//     PAINT, COMPOSITING ...), summed per name and divided by the adds.
// Libraries rotate by one place per round.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia_comparison/getx_shop.dart';
import 'package:lucia_comparison/lucia_shop.dart';
import 'package:lucia_comparison/riverpod_gen_shop.dart';
import 'package:lucia_comparison/riverpod_shop.dart';
import 'package:lucia_comparison/shared.dart';
import 'package:lucia_comparison/signals_shop.dart';

const rounds = int.fromEnvironment('ROUNDS', defaultValue: 10);
const adds = 150;

final shops = <String, Widget Function(FakeApi)>{
  'Lucia': LuciaShop.new,
  'Riverpod gen': RiverpodGenShop.new,
  'Riverpod': RiverpodShop.new,
  'GetX': GetxShop.new,
  'signals': SignalsShop.new,
  // Diagnosis only, never scored: Lucia's shop with the total folded over
  // `cart.peek` (untracked), to size the tracked-fold cost.
  'Lucia diag peek': _LuciaPeekShop.new,
};

class _LuciaPeekShop extends StatelessWidget {
  const _LuciaPeekShop(this.api);
  final FakeApi api;

  @override
  Widget build(BuildContext context) => Scope(
    create: [() => AsyncCell<List<Product>>.data(const []), ListCell<Product>.new],
    child: Builder(
      builder: (context) {
        final results = context.of<AsyncCell<List<Product>>>();
        final cart = context.of<ListCell<Product>>();
        return Column(
          children: [
            SearchField(
              onChanged: (q) => results.loadDebounced(
                const Duration(milliseconds: 300),
                () => api.search(q),
              ),
            ),
            Watch((_) => Text('Cart: ${cart.length}')),
            Watch((_) {
              cart.length; // subscribe once
              return Text(
                'Total: ${cart.peek.fold(0, (sum, p) => sum + p.price)}',
              );
            }),
            Watch(
              (_) => switch (results.state) {
                AsyncData(:final value) => Column(
                  children: [
                    for (final p in value)
                      Button('Add ${p.id}', onTap: () => cart.add(p)),
                  ],
                ),
                _ => const Text('Loading'),
              },
            ),
          ],
        );
      },
    ),
  );
}

double median(List<num> values) {
  final sorted = [...values]..sort();
  return sorted.isEmpty ? double.nan : sorted[sorted.length ~/ 2].toDouble();
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('frame probe', (tester) async {
    tester.binding.testTextInput.register();
    final names = shops.keys.toList();
    final dartFrame = <String, List<num>>{for (final n in names) n: []};
    final blocks = <String, List<Map<String, double>>>{
      for (final n in names) n: [],
    };

    Future<void> run(String lib) async {
      await tester.pumpWidget(app(shops[lib]!(FakeApi())));
      await tester.enterText(find.byType(EditableText), 'apple');
      final found = find.text('Add apple');
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (found.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final button = found.first;
      for (var i = 0; i < 20; i++) {
        await tester.tap(button);
        await tester.pump();
      }
      // Pass 1: Dart-side frame time.
      final times = <int>[];
      final sw = Stopwatch()..start();
      for (var i = 0; i < adds; i++) {
        await tester.tap(button);
        var t0 = 0;
        SchedulerBinding.instance.scheduleFrameCallback(
          (_) => t0 = sw.elapsedMicroseconds,
        );
        SchedulerBinding.instance.addPostFrameCallback(
          (_) => times.add(sw.elapsedMicroseconds - t0),
        );
        await tester.pump();
      }
      dartFrame[lib]!.add(median(times));
      // Pass 2: timeline blocks.
      debugProfileBuildsEnabled = true;
      FlutterTimeline.debugCollectionEnabled = true;
      FlutterTimeline.debugReset();
      for (var i = 0; i < adds; i++) {
        await tester.tap(button);
        await tester.pump();
      }
      final timings = FlutterTimeline.debugCollect();
      FlutterTimeline.debugCollectionEnabled = false;
      debugProfileBuildsEnabled = false;
      final sum = <String, double>{};
      for (final b in timings.timedBlocks) {
        sum[b.name] = (sum[b.name] ?? 0) + b.duration;
      }
      blocks[lib]!.add({for (final e in sum.entries) e.key: e.value / adds});
      expect(find.text('Cart: ${2 * adds + 20}'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
      Get.reset();
    }

    for (var round = 0; round < rounds; round++) {
      for (var i = 0; i < names.length; i++) {
        await run(names[(i + round) % names.length]);
      }
    }
    for (final lib in names) {
      final keys = {for (final m in blocks[lib]!) ...m.keys};
      final per = {
        for (final k in keys)
          k: double.parse(
            median([for (final m in blocks[lib]!) m[k] ?? 0]).toStringAsFixed(1),
          ),
      };
      final top = per.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      // ignore: avoid_print
      print(
        'PROBE ${jsonEncode({'lib': lib, 'dart_frame_us_rounds': dartFrame[lib], 'dart_frame_us_median': median(dartFrame[lib]!), 'blocks_us_per_add': {for (final e in top.take(16)) e.key: e.value}})}',
      );
    }
  }, timeout: Timeout.none);
}
