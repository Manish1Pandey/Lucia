// "Saving needs no setup" in a browser: no `Lucia.storage` line, so Lucia
// uses localStorage. A second storage opened on the same localStorage (what
// a reload sees) finds the saved values.
@TestOn('browser')
library;

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

import 'zero_setup.dart';

void main() {
  firstRead();
  test('localStorage is picked and keeps the values for the next load', () async {
    expect(Lucia.storage, isA<WebStorage>());
    final before = visits.peek;
    visits.set(before + 1);
    note.value = 'web-${before + 1}';
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final reloaded = await openStorage();
    expect(reloaded.read('zero.visits'), before + 1);
    expect(reloaded.read('zero.note'), 'web-${before + 1}');
    // ignore: avoid_print
    print('ZERO_SETUP web first_read_ms=${firstReadMicros / 1000}');
  });
}
