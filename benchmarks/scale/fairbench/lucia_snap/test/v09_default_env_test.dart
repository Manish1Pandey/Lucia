// FR-45/46: with nothing set up, development logs at `info`: store
// changes (`trace`) are printed only when asked for.
// Its own file: the test must be the first thing that touches Lucia.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class Cart extends Store<List<String>> {
  Cart() : super(const []);
  void add(String item) => action('add', () => set([...state, item]));
}

void main() {
  test('development default is info: a store change prints nothing', () {
    // First test in this isolate: nothing touched Lucia yet.
    final printed = <String>[];
    runZoned(
      () {
        expect(Lucia.env, LuciaEnv.development);
        expect(Lucia.logger.level, LogLevel.info);
        Cart().add('apple');
      },
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => printed.add(line),
      ),
    );
    expect(printed, isEmpty);
    expect(Logger.defaultLevel(LuciaEnv.development), LogLevel.info);
  });

  test('store changes are printed when trace is asked for', () {
    Logger.quietInTests = false;
    addTearDown(() {
      Logger.quietInTests = true;
      Lucia.resetServices();
    });
    Lucia.resetServices();
    final printed = <String>[];
    runZoned(
      () {
        expect(Lucia.logger.level, LogLevel.trace);
        Cart().add('apple');
      },
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => printed.add(line),
      ),
    );
    expect(printed.single, contains('TRACE [Cart] add: [] -> [apple]'));
  });
}
