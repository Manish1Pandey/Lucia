// Regression: StoreTracker must not dispose the inner cells that a
// TextCell or FormCells made before the test creates lazily during it.
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart'
    show StoreTracker, disposeStoresAfterEachTest;
import 'package:flutter_test/flutter_test.dart';

late TextCell email;
late TextCell name;
late FormCells form;

void main() {
  setUpAll(() {
    email = TextCell(validate: (t) => t.isEmpty ? 'required' : null);
    name = TextCell(text: 'a');
    form = FormCells([name]);
  });

  disposeStoresAfterEachTest();

  test('first test creates the inner cells lazily', () {
    email.set('a');
    email.set('');
    expect(email.error.state, 'required');
    expect(email.isValid.state, isFalse);
    name.set('b');
    expect(form.isDirty.state, isTrue);
  });

  test('inner cells still work in a later test', () {
    expect(email.error.isDisposed, isFalse);
    expect(email.isValid.isDisposed, isFalse);
    expect(form.isDirty.isDisposed, isFalse);
    email.set('b');
    expect(email.error.state, isNull);
    expect(email.isValid.state, isTrue);
    form.markSaved();
    expect(form.isDirty.state, isFalse);
    name.set('c');
    expect(form.isDirty.state, isTrue);
  });

  test('inner cells of an owner made in the test are still disposed', () {
    final tracker = StoreTracker.start();
    final local = TextCell(validate: (t) => t.isEmpty ? 'x' : null);
    final group = FormCells([local]);
    final error = local.error;
    expect(group.isDirty.state, isFalse);
    tracker.stop();
    expect(local.isDisposed, isTrue);
    expect(error.isDisposed, isTrue);
  });
}
