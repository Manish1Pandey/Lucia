import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class FormStore extends Store<List<String>> {
  FormStore() : super(const []);

  late final input = textCell();
  late final email = textCell(
    text: 'a',
    validate: Validators.email(),
    validateOn: ValidateOn.submit,
  );

  void submit() {
    set([...state, input.value]);
    input.clear();
  }
}

void main() {
  test('textCell is a TextCell owned by the store', () {
    final store = FormStore();
    final input = store.input;
    final controller = input.controller;
    controller.text = 'milk';
    expect(input.value, 'milk');
    store.submit();
    expect(store.state, ['milk']);
    expect(controller.text, '');

    expect(store.email.value, 'a');
    expect(store.email.error.state, isNull); // validateOn: submit
    expect(store.email.validateNow(), isFalse);

    store.dispose();
    expect(input.isDisposed, isTrue);
    expect(store.email.isDisposed, isTrue);
  });

  testWidgets('a Scope.watch screen disposes the field with its store', (
    tester,
  ) async {
    late FormStore store;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Scope.watch(
          () => store = FormStore(),
          (s) => Column(
            children: [
              Text('${s.state.length} items'),
              EditableText(
                controller: s.input.controller,
                focusNode: s.input.focusNode,
                style: const TextStyle(),
                cursorColor: const Color(0xFF000000),
                backgroundCursorColor: const Color(0xFF000000),
                onSubmitted: (_) => s.submit(),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(EditableText), 'eggs');
    expect(store.input.value, 'eggs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('1 items'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(store.input.isDisposed, isTrue);
  });
}
