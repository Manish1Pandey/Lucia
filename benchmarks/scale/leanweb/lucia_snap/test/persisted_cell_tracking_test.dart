import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  test('a Derived follows a PersistedCell', () {
    Lucia.storage = MemoryStorage();
    final cell = PersistedCell('tracked', 1);
    final twice = Derived(() => cell.value * 2);
    expect(twice.state, 2);
    cell.value = 3;
    expect(twice.state, 6);
  });
}
