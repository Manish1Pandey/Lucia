// FR-37 stress cases, run on a real device in release mode, one library
// per run: --dart-define=LIB=Lucia|Riverpod|BLoC|GetX.
//  A. many stores: 400 counters, one listening tile each.
//  B. cancelling search box: every keystroke starts a request before the
//     previous one answers; only the last answer may show.
//  C. shop screen: frame cost of a cart change.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia_comparison/bloc_shop.dart';
import 'package:lucia_comparison/getx_shop.dart';
import 'package:lucia_comparison/lucia_shop.dart';
import 'package:lucia_comparison/riverpod_shop.dart';
import 'package:lucia_comparison/shared.dart';
import 'package:lucia_comparison/stress_grids.dart';

const lib = String.fromEnvironment('LIB', defaultValue: 'Lucia');

final shops = <String, Widget Function(FakeApi)>{
  'Lucia': LuciaShop.new,
  'Riverpod': RiverpodShop.new,
  'BLoC': BlocShop.new,
  'GetX': GetxShop.new,
};

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  final report = <String, Object?>{'lib': lib};

  Future<void> frames(WidgetTester tester, Duration d) async {
    final end = DateTime.now().add(d);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('A. many stores ($lib)', (tester) async {
    // On a device the real keyboard is used; route enterText to the app.
    tester.binding.testTextInput.register();
    const n = 400;
    final grid = grids[lib]!(n);
    await tester.pumpWidget(app(grid.build()));
    await tester.pump();
    Builds.reset();
    final all = Stopwatch()..start();
    await binding.watchPerformance(() async {
      for (var round = 0; round < 30; round++) {
        grid.tickAll();
        await tester.pump();
      }
    }, reportKey: 'A_frames_tick_all');
    all.stop();
    expect(find.text('30'), findsNWidgets(n));
    report['A_tick_all_us'] = all.elapsedMicroseconds / 30;
    report['A_tile_builds_tick_all'] = Builds.of('tile');
    Builds.reset();
    final one = Stopwatch()..start();
    for (var round = 0; round < 30; round++) {
      grid.tickOne(round);
      await tester.pump();
    }
    one.stop();
    report['A_tick_one_us'] = one.elapsedMicroseconds / 30;
    report['A_tile_builds_tick_one'] = Builds.of('tile');
    expect(Builds.of('tile'), 30); // only the changed tile rebuilds
    grid.dispose();
    await tester.pumpWidget(const SizedBox());
    Get.reset();
  });

  testWidgets('B. cancelling search box ($lib)', (tester) async {
    // On a device the real keyboard is used; route enterText to the app.
    tester.binding.testTextInput.register();
    final api = FakeApi(latency: const Duration(milliseconds: 500));
    await tester.pumpWidget(app(shops[lib]!(api)));
    await tester.pump();
    const query = 'pineapple';
    final timer = Stopwatch()..start();
    await binding.watchPerformance(() async {
      for (var i = 1; i <= query.length; i++) {
        await tester.enterText(
          find.byType(EditableText),
          query.substring(0, i),
        );
        // 350 ms: past the 300 ms debounce, before the 500 ms answer.
        await frames(tester, const Duration(milliseconds: 350));
      }
      final limit = DateTime.now().add(const Duration(seconds: 10));
      while (find.text('Add pineapple').evaluate().isEmpty) {
        if (DateTime.now().isAfter(limit)) {
          fail('no pineapple result after 10 s; requests: ${api.calls}');
        }
        await tester.pump(const Duration(milliseconds: 16));
      }
    }, reportKey: 'B_frames_search');
    report['B_until_result_ms'] = timer.elapsedMilliseconds;
    await frames(
      tester,
      const Duration(seconds: 1),
    ); // late answers must not win
    expect(find.text('Add pineapple'), findsOneWidget);
    expect(find.text('Add apple'), findsNothing);
    report['B_requests'] = api.calls;
    await tester.pumpWidget(const SizedBox());
    await frames(tester, const Duration(milliseconds: 600));
    Get.reset();
  });

  testWidgets('C. shop: frame cost of a cart change ($lib)', (tester) async {
    // On a device the real keyboard is used; route enterText to the app.
    tester.binding.testTextInput.register();
    final api = FakeApi();
    await tester.pumpWidget(app(shops[lib]!(api)));
    await tester.enterText(find.byType(EditableText), 'apple');
    await frames(tester, const Duration(milliseconds: 600));
    final button = find.text('Add apple').first;
    const adds = 200;
    final timer = Stopwatch()..start();
    await binding.watchPerformance(() async {
      for (var i = 0; i < adds; i++) {
        await tester.tap(button);
        await tester.pump();
      }
    }, reportKey: 'C_frames_cart');
    timer.stop();
    expect(find.text('Cart: $adds'), findsOneWidget);
    report['C_us_per_add'] = timer.elapsedMicroseconds / adds;
    await tester.pumpWidget(const SizedBox());
    Get.reset();
    binding.reportData = {...?binding.reportData, ...report};
  });
}
