import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class LoginStore extends Store<void> {
  LoginStore() : super(null);
  late final email = own(TextCell(validate: Validators.email()));
  late final password = own(
    TextCell(
      validate: Validators.all([
        Validators.required(),
        Validators.minLength(8),
      ]),
    ),
  );
  late final form = own(FormCells([email, password]));
}

void main() {
  test('validates on change by default', () {
    final c = TextCell(validate: Validators.required());
    expect(c.error.peek, isNull);
    expect(c.isValid.state, isFalse);
    c.value = 'a';
    expect(c.error.peek, isNull);
    c.value = ' ';
    expect(c.error.peek, 'Required');
    c.dispose();
  });

  test('submit mode shows errors only after validateNow, then follows', () {
    final c = TextCell(
      validate: Validators.minLength(3),
      validateOn: ValidateOn.submit,
    );
    c.value = 'a';
    expect(c.error.peek, isNull);
    expect(c.validateNow(), isFalse);
    expect(c.error.peek, 'At least 3 characters');
    c.value = 'abc';
    expect(c.error.peek, isNull);
    c.dispose();
  });

  test('without validate nothing is created and it is always valid', () {
    final c = TextCell();
    expect(c.validateNow(), isTrue);
    expect(c.isValid.state, isTrue);
    c.dispose();
  });

  test('validators', () {
    expect(Validators.email()('a@b.co'), isNull);
    expect(Validators.email()('a@b'), 'Invalid email');
    expect(Validators.required('x')(''), 'x');
    expect(Validators.maxLength(2)('abc'), isNotNull);
    expect(Validators.email()(''), 'Invalid email');
    expect(Validators.minLength(3)(''), isNotNull);
    expect(Validators.optional(Validators.email())(''), isNull);
    expect(Validators.optional(Validators.email())('x'), isNotNull);
    expect(Validators.pattern(RegExp(r'^\d+$'))('a1'), isNotNull);
    final a = TextCell(text: 'p');
    expect(Validators.sameAs(a)('p'), isNull);
    expect(Validators.sameAs(a)('q'), 'Does not match');
    a.dispose();
  });

  test('form isValid, errors, submit, reset', () async {
    final s = LoginStore();
    final f = s.form;
    expect(f.isValid.state, isFalse);
    var sent = 0;
    expect(await f.submit(() => sent++), isFalse);
    expect(sent, 0);
    expect(f.errors.state, ['Invalid email', 'Required']);

    s.email.value = 'a@b.co';
    s.password.value = 'longenough';
    expect(f.isValid.state, isTrue);
    expect(f.errors.state, isEmpty);

    final running = f.submit(() async => sent++);
    expect(f.isSubmitting.peek, isTrue);
    expect(await f.submit(() => sent += 100), isFalse); // ignored while busy
    expect(await running, isTrue);
    expect(sent, 1);
    expect(f.isSubmitting.peek, isFalse);

    f.reset();
    expect(s.email.value, '');
    expect(f.errors.state, isEmpty);
    expect(f.isValid.state, isFalse);
    s.dispose();
  });

  test('submit rethrows and clears isSubmitting', () async {
    final c = TextCell(text: 'x');
    final f = FormCells([c]);
    await expectLater(f.submit(() => throw StateError('no')), throwsStateError);
    expect(f.isSubmitting.peek, isFalse);
    f.dispose();
    c.dispose();
  });

  testWidgets('Watch shows the error and the field edits it', (tester) async {
    final s = LoginStore();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            EditableText(
              controller: s.email.controller,
              focusNode: s.email.focusNode,
              style: const TextStyle(fontSize: 16),
              cursorColor: const Color(0xFF000000),
              backgroundCursorColor: const Color(0xFFCCCCCC),
            ),
            Watch((_) => Text('err: ${s.email.error.state}')),
            Watch((_) => Text('ok: ${s.form.isValid.state}')),
          ],
        ),
      ),
    );
    await tester.enterText(find.byType(EditableText), 'bad');
    await tester.pump();
    expect(find.text('err: Invalid email'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'a@b.co');
    await tester.pump();
    expect(find.text('err: null'), findsOneWidget);
    s.password.value = 'longenough';
    await tester.pump();
    expect(find.text('ok: true'), findsOneWidget);
    s.dispose();
  });

  testWidgets('locale drives Watch and toLocale', (tester) async {
    Lucia.locale.value = 'en';
    final t = Translations({
      'en': {'hi': 'Hello'},
      'hi': {'hi': 'नमस्ते'},
    });
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Watch((_) => Text(t('hi'))),
      ),
    );
    expect(find.text('Hello'), findsOneWidget);
    Lucia.locale.value = 'hi';
    await tester.pump();
    expect(find.text('नमस्ते'), findsOneWidget);
    expect('pt-BR'.toLocale(), const Locale('pt', 'BR'));
    expect('zh_Hant_TW'.toLocale().scriptCode, 'Hant');
    Lucia.locale.value = 'en';
  });
}
