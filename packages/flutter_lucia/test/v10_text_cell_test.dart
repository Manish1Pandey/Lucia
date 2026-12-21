import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class NotesStore extends Store<List<String>> {
  NotesStore() : super(const []);
  late final input = own(TextCell());

  void submit() {
    if (input.value.trim().isEmpty) return;
    set([...state, input.value.trim()]);
    input.clear();
  }
}

class NotesScreen extends StatelessWidget {
  const NotesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final notes = context.of<NotesStore>();
    return Column(
      children: [
        EditableText(
          controller: notes.input.controller,
          focusNode: notes.input.focusNode,
          style: const TextStyle(fontSize: 16),
          cursorColor: const Color(0xFF000000),
          backgroundCursorColor: const Color(0xFFCCCCCC),
          onSubmitted: (_) => notes.submit(),
        ),
        Watch((_) => Text('typed: ${notes.input}')),
        Watch((_) => Text('notes: ${notes.state.join(',')}')),
      ],
    );
  }
}

Widget app(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Scope(create: [NotesStore.new], child: child),
);

void main() {
  testWidgets('typing updates the cell; submit clears the field', (
    tester,
  ) async {
    await tester.pumpWidget(app(const NotesScreen()));
    await tester.enterText(find.byType(EditableText), 'milk');
    await tester.pump();
    expect(find.text('typed: milk'), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('notes: milk'), findsOneWidget);
    expect(find.text('typed: '), findsOneWidget);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.controller.text, '');
  });

  testWidgets('set from code shows in the field, cursor at the end', (
    tester,
  ) async {
    await tester.pumpWidget(app(const NotesScreen()));
    final store = tester.element(find.byType(NotesScreen)).of<NotesStore>();
    store.input.value = 'bread';
    await tester.pump();
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.controller.text, 'bread');
    expect(
      field.controller.selection,
      const TextSelection.collapsed(offset: 5),
    );
    store.input.update((t) => '$t!');
    expect(field.controller.text, 'bread!');
  });

  testWidgets('controller and focus node are disposed with the screen', (
    tester,
  ) async {
    await tester.pumpWidget(app(const NotesScreen()));
    final store = tester.element(find.byType(NotesScreen)).of<NotesStore>();
    final controller = store.input.controller;
    final focus = store.input.focusNode;
    await tester.pumpWidget(const SizedBox());
    expect(store.isDisposed, isTrue);
    expect(store.input.isDisposed, isTrue);
    // A disposed ChangeNotifier throws when a listener is added.
    expect(() => controller.addListener(() {}), throwsFlutterError);
    expect(() => focus.addListener(() {}), throwsFlutterError);
  });

  test('selection changes alone are not state changes', () {
    final cell = TextCell(text: 'abc');
    var changes = 0;
    cell
      ..addListener(() => changes++)
      ..controller.selection = const TextSelection.collapsed(offset: 1);
    expect(changes, 0);
    cell.controller.text = 'abcd';
    expect(changes, 1);
    expect(cell.value, 'abcd');
    cell.dispose();
  });

  test('typing is reported as the action edit; set as set', () {
    final transitions = <Transition<Object?>>[];
    final observer = _Recorder(transitions);
    Lucia.observer = observer;
    addTearDown(() => Lucia.observer = null);
    final cell = TextCell();
    cell.controller.text = 'a';
    cell.set('b');
    expect([for (final t in transitions) t.method], ['edit', 'set']);
    cell.dispose();
  });

  test('typing passes a strict action rule', () {
    Lucia.actionRule = ActionRule.required;
    addTearDown(() => Lucia.actionRule = ActionRule.optional);
    final cell = TextCell();
    cell.controller.text = 'a';
    expect(cell.value, 'a');
    cell.dispose();
  });

  test('without a controller it is a plain String cell', () {
    final cell = TextCell(text: 'x', label: 'search');
    expect(cell.label, 'search');
    cell.clear();
    expect(cell.value, '');
    cell.dispose();
    cell.dispose(); // twice is fine
  });
}

class _Recorder extends LuciaObserver {
  _Recorder(this.transitions);
  final List<Transition<Object?>> transitions;
  @override
  void onTransition(Transition<Object?> transition) =>
      transitions.add(transition);
}
