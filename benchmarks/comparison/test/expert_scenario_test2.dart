// Same scenario and counts as scenario_test.dart, run on the expert rewrites
// in lib/expert/ (Riverpod, BLoC, MobX, Redux), next to the original files.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/expert/bloc_shop.dart';
import 'package:lucia_comparison/expert/mobx_shop.dart';
import 'package:lucia_comparison/expert/redux_shop.dart';
import 'package:lucia_comparison/expert/riverpod_shop.dart';
import 'package:lucia_comparison/bloc_cubit_shop.dart';
import 'package:lucia_comparison/bloc_shop.dart';
import 'package:lucia_comparison/lucia_shop.dart';
import 'package:lucia_comparison/mobx_shop.dart';
import 'package:lucia_comparison/redux_shop.dart';
import 'package:lucia_comparison/riverpod_gen_shop.dart';
import 'package:lucia_comparison/riverpod_shop.dart';

import 'scenario_test.dart' show Shop, codeSize, scenario;

/// name: (expert build, expert file)
final experts = <String, (Shop, String)>{
  'Riverpod': (RiverpodExpertShop.new, 'lib/expert/riverpod_shop.dart'),
  'BLoC': (BlocExpertShop.new, 'lib/expert/bloc_shop.dart'),
  'MobX': (MobxExpertShop.new, 'lib/expert/mobx_shop.dart'),
  'Redux': (ReduxExpertShop.new, 'lib/expert/redux_shop.dart'),
};

/// The original versions, measured the same way for the side-by-side table.
final originals = <String, (Shop, String)>{
  'Lucia': (LuciaShop.new, 'lib/lucia_shop.dart'),
  'Riverpod': (RiverpodShop.new, 'lib/riverpod_shop.dart'),
  'Riverpod gen': (RiverpodGenShop.new, 'lib/riverpod_gen_shop.dart'),
  'BLoC': (BlocShop.new, 'lib/bloc_shop.dart'),
  'BLoC Cubit': (BlocCubitShop.new, 'lib/bloc_cubit_shop.dart'),
  'MobX': (MobxShop.new, 'lib/mobx_shop.dart'),
  'Redux': (ReduxShop.new, 'lib/redux_shop.dart'),
};

final results = <String, Map<String, Object>>{};

void main() {
  for (final MapEntry(key: name, value: (build, path)) in experts.entries) {
    testWidgets('$name expert: scenario', (tester) async {
      final r = await scenario(tester, build);
      results['$name expert'] = {...r, ...codeSize(path)};
      expect(r['requests_for_3_keystrokes'], 1, reason: '$name debounce');
      expect(r['search_ok'], isTrue, reason: '$name search');
      expect(r['cart_ok'], isTrue, reason: '$name cart');
      expect(r['latest_wins_ok'], isTrue, reason: '$name latest wins');
      expect(r['error_ok'], isTrue, reason: '$name error');
      expect(r['retry_ok'], isTrue, reason: '$name retry');
    });
  }

  for (final MapEntry(key: name, value: (build, path)) in originals.entries) {
    testWidgets('$name original: scenario', (tester) async {
      // Same exception as scenario_test.dart: the Bloc version's steps 3-4
      // run with real timers in bloc_real_timers_test.dart.
      final r = await scenario(tester, build, fakeClockSafe: name != 'BLoC');
      results['$name original'] = {...r, ...codeSize(path)};
    });
  }

  tearDownAll(() {
    for (final MapEntry(key: name, value: r) in results.entries) {
      final checks = [
        for (final k in ['search', 'cart', 'latest_wins', 'error', 'retry'])
          '$k=${r['${k}_ok']}',
      ].join(' ');
      // ignore: avoid_print
      print(
        'ROW $name | lines ${r['lines']} | classes ${r['classes']} | '
        'globals ${r['top_level_globals']} | requests '
        '${r['requests_for_3_keystrokes']} | search builds '
        '${r['builds_during_search']} | add builds '
        '${r['builds_during_2_adds']} | $checks',
      );
    }
    Directory('results').createSync();
    File('results/expert_scenario2.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });
}
