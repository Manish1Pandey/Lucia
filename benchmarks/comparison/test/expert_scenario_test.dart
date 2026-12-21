// Runs the same scenario and the same size counting as scenario_test.dart on
// the expert GetX / Provider / signals versions, next to the originals.
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:lucia_comparison/expert/getx_shop.dart';
import 'package:lucia_comparison/expert/provider_shop.dart';
import 'package:lucia_comparison/expert/signals_shop.dart';
import 'package:lucia_comparison/getx_shop.dart';
import 'package:lucia_comparison/provider_shop.dart';
import 'package:lucia_comparison/signals_shop.dart' show SignalsShop;

import 'scenario_test.dart' show Shop, codeSize, scenario;

final shops = <String, (Shop, String)>{
  'GetX': (GetxShop.new, 'lib/getx_shop.dart'),
  'GetX expert': (GetxExpertShop.new, 'lib/expert/getx_shop.dart'),
  'Provider': (ProviderShop.new, 'lib/provider_shop.dart'),
  'Provider expert': (ProviderExpertShop.new, 'lib/expert/provider_shop.dart'),
  'signals': (SignalsShop.new, 'lib/signals_shop.dart'),
  'signals expert': (SignalsExpertShop.new, 'lib/expert/signals_shop.dart'),
};

final results = <String, Map<String, Object>>{};

void main() {
  tearDown(Get.reset);

  for (final MapEntry(key: name, value: (build, path)) in shops.entries) {
    testWidgets('$name: scenario', (tester) async {
      final r = await scenario(tester, build);
      results[name] = {...r, ...codeSize(path)};
      expect(r['requests_for_3_keystrokes'], 1, reason: '$name debounce');
      expect(r['search_ok'], isTrue, reason: '$name search');
      expect(r['cart_ok'], isTrue, reason: '$name cart');
      expect(r['latest_wins_ok'], isTrue, reason: '$name latest wins');
      expect(r['error_ok'], isTrue, reason: '$name error');
      expect(r['retry_ok'], isTrue, reason: '$name retry');
    });
  }

  tearDownAll(() {
    for (final MapEntry(key: name, value: r) in results.entries) {
      // ignore: avoid_print
      print(
        'ROW $name | lines ${r['lines']} | classes ${r['classes']} | '
        'globals ${r['top_level_globals']} | '
        'search builds ${r['builds_during_search']} | '
        'add builds ${r['builds_during_2_adds']}',
      );
    }
  });
}
