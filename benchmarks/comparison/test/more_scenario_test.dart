// The same six-step user session and the same counting as scenario_test.dart
// (imported from there, not copied), for the libraries added in lib/more/.
// Lucia runs alongside as the reference.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/lucia_shop.dart';
import 'package:lucia_comparison/more/plain_shop.dart';
import 'package:lucia_comparison/more/solidart_shop.dart';
import 'package:lucia_comparison/more/state_beacon_shop.dart';
import 'package:lucia_comparison/more/watch_it_shop.dart';

import 'scenario_test.dart' show Shop, codeSize, scenario;

final shops = <String, (Shop, String)>{
  'Lucia': (LuciaShop.new, 'lib/lucia_shop.dart'),
  'get_it + watch_it': (WatchItShop.new, 'lib/more/watch_it_shop.dart'),
  'solidart': (SolidartShop.new, 'lib/more/solidart_shop.dart'),
  'state_beacon': (StateBeaconShop.new, 'lib/more/state_beacon_shop.dart'),
  'Flutter (ValueNotifier)': (PlainShop.new, 'lib/more/plain_shop.dart'),
};

final results = <String, Map<String, Object>>{};

void main() {
  for (final MapEntry(key: name, value: (build, path)) in shops.entries) {
    testWidgets('$name: scenario', (tester) async {
      final r = await scenario(tester, build);
      results[name] = {...r, ...codeSize(path)};
      // ignore: avoid_print
      print('SCENARIO $name ${jsonEncode(results[name])}');
      expect(r['requests_for_3_keystrokes'], 1, reason: '$name debounce');
      expect(r['search_ok'], isTrue, reason: '$name search');
      expect(r['cart_ok'], isTrue, reason: '$name cart');
      expect(r['latest_wins_ok'], isTrue, reason: '$name latest wins');
      expect(r['error_ok'], isTrue, reason: '$name error');
      expect(r['retry_ok'], isTrue, reason: '$name retry');
    });
  }

  tearDownAll(() {
    Directory('results').createSync();
    File('results/more_scenario.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });
}
