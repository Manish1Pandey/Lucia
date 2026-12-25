// Runs with no Flutter binding on purpose: do not add testWidgets here.
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

void main() {
  test('validate() returns false without a widgets binding', () {
    final email = TextCell(validate: Validators.required());
    final form = FormCells([email]);
    expect(form.validate(), isFalse);
    expect(email.error.state, 'Required');
  });

  test('submit() returns false without a widgets binding', () async {
    final email = TextCell(validate: Validators.required());
    final form = FormCells([email]);
    var ran = false;
    expect(await form.submit(() => ran = true), isFalse);
    expect(ran, isFalse);
  });
}
