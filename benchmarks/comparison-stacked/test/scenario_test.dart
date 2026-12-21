// The scenario and codeSize helpers are copied unchanged from
// ../comparison/test/scenario_test.dart, so the numbers line up.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison_stacked/lucia_shop.dart';
import 'package:lucia_comparison_stacked/shared.dart';
import 'package:lucia_comparison_stacked/stacked_shop.dart';

typedef Shop = Widget Function(FakeApi api);

final shops = <String, (Shop, String)>{
  'Lucia': (LuciaShop.new, 'lib/lucia_shop.dart'),
  'stacked': (StackedShop.new, 'lib/stacked_shop.dart'),
};

final results = <String, Map<String, Object>>{};

bool shows(String text) => find.text(text).evaluate().isNotEmpty;
bool showsPart(String text) => find.textContaining(text).evaluate().isNotEmpty;

/// The same user session for every implementation.
Future<Map<String, Object>> scenario(
  WidgetTester tester,
  Shop build, {
  bool fakeClockSafe = true,
}) async {
  final api = FakeApi();
  final field = find.byType(EditableText);
  await tester.pumpWidget(app(build(api)));
  Builds.reset();

  // 1. Type "a", "ap", "app" 50 ms apart: one request, after 300 ms quiet.
  for (final q in ['a', 'ap', 'app']) {
    await tester.enterText(field, q);
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();
  final requests = api.calls;
  final searchOk =
      shows('Add apple') && shows('Add pineapple') && !shows('Add pear');
  final searchBuilds = Map.of(Builds.counts);
  Builds.reset();

  // 2. Add two products: only badge and total should rebuild.
  await tester.tap(find.text('Add apple'));
  await tester.pump();
  await tester.tap(find.text('Add pineapple'));
  await tester.pump();
  final cartOk = shows('Cart: 2') && shows('Total: 120');
  final addBuilds = Map.of(Builds.counts);

  if (!fakeClockSafe) {
    // Steps 3-4 are checked with real timers instead (see bloc_real_timers_test).
    await tester.pumpWidget(const SizedBox());
    return {
      'requests_for_3_keystrokes': requests,
      'search_ok': searchOk,
      'cart_ok': cartOk,
      'latest_wins_ok': 'real-timer test',
      'error_ok': 'real-timer test',
      'retry_ok': 'real-timer test',
      'builds_during_search': searchBuilds,
      'builds_during_2_adds': addBuilds,
    };
  }

  // 3. A slow request overtaken by a fast one: the late answer must lose.
  await tester.enterText(field, 'slow');
  await tester.pump(
    const Duration(milliseconds: 310),
  ); // slow fetch (500 ms) running
  await tester.enterText(field, 'pea');
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 100)); // "pea" answered
  await tester.pump(const Duration(milliseconds: 300)); // "slow" answers now
  await tester.pump();
  final latestOk =
      shows('Add pear') && shows('Add peach') && !shows('Add apple');

  // 4. Failure shows an error with Retry; Retry recovers.
  api.fail = true;
  await tester.enterText(field, 'plum');
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();
  final errorOk = showsPart('Error:') && shows('Retry');
  api.fail = false;
  await tester.tap(find.text('Retry'));
  await tester.pump();
  // 400 ms for everyone: Riverpod's debounce lives inside the provider, so
  // its Retry waits the 300 ms debounce again before fetching.
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
  final retryOk = shows('Add plum') && !showsPart('Error:');

  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  return {
    'requests_for_3_keystrokes': requests,
    'search_ok': searchOk,
    'cart_ok': cartOk,
    'latest_wins_ok': latestOk,
    'error_ok': errorOk,
    'retry_ok': retryOk,
    'builds_during_search': searchBuilds,
    'builds_during_2_adds': addBuilds,
  };
}

Map<String, int> codeSize(String path) {
  final lines = File(path).readAsLinesSync().map((l) => l.trim());
  final code = lines.where(
    (l) => l.isNotEmpty && !l.startsWith('//') && !l.startsWith('import '),
  );
  final types = lines.where(
    (l) => RegExp(r'^(sealed |final |abstract )*class ').hasMatch(l),
  );
  // Top-level (unindented) variables, e.g. Riverpod providers.
  final providersOrGlobals = File(path)
      .readAsLinesSync()
      .where((l) => RegExp(r'^final \w+ = ').hasMatch(l));
  return {
    'lines': code.length,
    'classes': types.length,
    'top_level_globals': providersOrGlobals.length,
  };
}

void main() {
  for (final MapEntry(key: name, value: (build, path)) in shops.entries) {
    testWidgets('$name: scenario', (tester) async {
      final r = await scenario(tester, build);
      results[name] = {...r, ...codeSize(path)};
      // Every version must do the job; the numbers only count if it does.
      expect(r['search_ok'], isTrue, reason: '$name search');
      expect(r['cart_ok'], isTrue, reason: '$name cart');
      expect(r['latest_wins_ok'], isTrue, reason: '$name latest wins');
      expect(r['error_ok'], isTrue, reason: '$name error');
      expect(r['retry_ok'], isTrue, reason: '$name retry');
    });
  }

  tearDownAll(() {
    Directory('results').createSync();
    File('results/scenario.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });
}
