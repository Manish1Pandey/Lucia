// WebStorage.clear with nested prefixes, in a real browser:
//   flutter test --platform chrome test/web_storage_nested_prefix_test.dart
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  test('clear keeps the items of a longer prefix', () async {
    final admin = await openStorage(webPrefix: 'nest:admin:');
    final main = WebStorage(prefix: 'nest:');
    await main.write('x', 1);
    await admin.write('y', 2);
    await main.clear();
    expect(main.read('x'), isNull);
    expect(admin.read('y'), 2);
    await admin.clear();
    expect(admin.read('y'), isNull);
  });
}
