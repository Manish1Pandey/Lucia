// The same 6 checks, code counts and rebuild counts as scenario_test.dart,
// for async_redux, states_rebuilder and flutter_hooks, with Lucia alongside.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/lucia_shop.dart';
import 'package:lucia_comparison/more2/async_redux_shop.dart';
import 'package:lucia_comparison/more2/hooks_shop.dart';
import 'package:lucia_comparison/more2/states_rebuilder_shop.dart'
    show StatesRebuilderShop;

import 'scenario_test.dart' show Shop, codeSize, scenario;

final shops = <String, (Shop, String)>{
  'Lucia': (LuciaShop.new, 'lib/lucia_shop.dart'),
  'async_redux': (AsyncReduxShop.new, 'lib/more2/async_redux_shop.dart'),
  'states_rebuilder': (
    StatesRebuilderShop.new,
    'lib/more2/states_rebuilder_shop.dart',
  ),
  'flutter_hooks': (HooksShop.new, 'lib/more2/hooks_shop.dart'),
};

final results = <String, Map<String, Object>>{};

void main() {
  for (final MapEntry(key: name, value: (build, path)) in shops.entries) {
    testWidgets('$name: scenario', (tester) async {
      final r = await scenario(tester, build);
      results[name] = {...r, ...codeSize(path)};
      // ignore: avoid_print
      print('SCENARIO $name ${jsonEncode(results[name])}');
      expect(r['search_ok'], isTrue, reason: '$name search');
      expect(r['cart_ok'], isTrue, reason: '$name cart');
      expect(r['latest_wins_ok'], isTrue, reason: '$name latest wins');
      expect(r['error_ok'], isTrue, reason: '$name error');
      expect(r['retry_ok'], isTrue, reason: '$name retry');
    });
  }

  tearDownAll(() {
    Directory('results').createSync();
    File('results/more2_scenario.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });
}
