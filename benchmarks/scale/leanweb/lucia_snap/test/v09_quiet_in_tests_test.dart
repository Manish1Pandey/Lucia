// Under `flutter test` development's default logger (info) leaves store changes
// out, so tests that change state often stay fast and readable. Its own
// file: the test must be the first thing that touches Lucia.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  test('a flutter test run prints no store changes by default', () {
    final printed = <String>[];
    runZoned(
      () {
        expect(Lucia.env, LuciaEnv.development);
        final items = ListCell<int>([]);
        for (var i = 0; i < 1000; i++) {
          items.add(i);
        }
        items.dispose();
      },
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => printed.add(line),
      ),
    );
    expect(printed, isEmpty);
    expect(Lucia.logger.level, LogLevel.info);
  }, testOn: 'vm');
}
