// Undo / redo is exempt from interceptors, StoreHooks.intercept and
// Lucia.actionRule only for the step being replayed: changes that its
// listeners make (on any store, or on the same one) are vetted and
// recorded as usual.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

class _Editor extends Store<int> with Undo<int> {
  _Editor() : super(0);
  void put(int v) => action('put', () => set(v));
}

class _Clamped extends Store<int> with StoreHooks<int> {
  _Clamped() : super(0);
  void put(int v) => action('put', () => set(v));
  @override
  int intercept(int previous, int next) => next > 5 ? 5 : next;
}

class _Fixer extends LuciaObserver {
  _Fixer(this.list);
  final ListCell<int> list;
  bool on = true;
  @override
  void onTransition(Transition<Object?> transition) {
    if (on && identical(transition.store, list) && list.length == 1) {
      on = false;
      list.add(100);
    }
  }
}

void main() {
  tearDown(() => Lucia.actionRule = ActionRule.optional);

  test('a listener change during undo still passes interceptors', () {
    final editor = _Editor();
    final mirror = Cell(0);
    final stop = Lucia.addInterceptor(
      (store, previous, next) =>
          identical(store, mirror) && next is int && next > 5 ? 5 : next,
    );
    addTearDown(stop.dispose);
    editor.addListener(() => mirror.set(editor.peek));
    editor.put(10);
    editor.put(20);
    expect(mirror.state, 5);
    editor.undo();
    expect(editor.state, 10);
    expect(mirror.state, 5);
    editor.redo();
    expect(editor.state, 20);
    expect(mirror.state, 5);
  });

  test('a listener change during undo still runs StoreHooks.intercept', () {
    final editor = _Editor();
    final mirror = _Clamped();
    editor.addListener(() => mirror.put(editor.peek));
    editor.put(10);
    editor.put(20);
    expect(mirror.state, 5);
    editor.undo();
    expect(mirror.state, 5);
  });

  test('the undone store itself is still not intercepted', () {
    final editor = _Editor();
    editor.put(3);
    final stop = Lucia.addInterceptor(
      (store, previous, next) => store is _Editor ? previous : next,
    );
    addTearDown(stop.dispose);
    editor.undo();
    expect(editor.state, 0);
    editor.redo();
    expect(editor.state, 3);
  });

  test('a listener change during undo still obeys actionRule', () {
    final editor = _Editor();
    final other = Cell(0);
    final errors = <Object>[];
    editor.addListener(() {
      try {
        other.set(editor.peek + 50);
      } on StateError catch (e) {
        errors.add(e);
      }
    });
    editor.put(1);
    editor.put(2);
    // The listener ran inside put's action, so those changes went through.
    expect(other.state, 52);
    errors.clear();
    Lucia.actionRule = ActionRule.required;
    expect(() => other.set(99), throwsStateError);
    // The undo step itself is allowed; the listener's change is not.
    editor.undo();
    expect(editor.state, 1);
    expect(errors, hasLength(1));
    expect(errors.single, isA<StateError>());
    expect(other.state, 52);
  });

  test('a listener change to the same Undo store is recorded', () {
    final editor = _Editor();
    editor.put(1);
    editor.put(2);
    var fixing = true;
    editor.addListener(() {
      if (fixing && editor.peek == 1) editor.put(100);
    });
    editor.undo();
    fixing = false;
    expect(editor.state, 100);
    expect(editor.canRedo, isFalse);
    editor.undo();
    expect(editor.state, 1);
    editor.undo();
    expect(editor.state, 0);
    editor.redo();
    editor.redo();
    expect(editor.state, 100);
  });

  test('collections: a listener change during undo passes interceptors', () {
    final list = ListCell<int>.undoable();
    final mirror = Cell(0);
    final stop = Lucia.addInterceptor(
      (store, previous, next) =>
          identical(store, mirror) && next is int && next > 5 ? 5 : next,
    );
    addTearDown(stop.dispose);
    list.addListener(() => mirror.set(list.length * 10));
    list.add(1);
    list.add(2);
    expect(mirror.state, 5);
    list.undo();
    expect(list.toList(), [1]);
    expect(mirror.state, 5);
  });

  test('collections: a listener change during undo is recorded', () {
    final list = ListCell<int>.undoable();
    list.add(1);
    list.add(2);
    var fixing = true;
    list.addListener(() {
      if (fixing && list.length == 1) list.add(100);
    });
    list.undo();
    fixing = false;
    expect(list.toList(), [1, 100]);
    expect(list.canRedo, isFalse);
    list.undo();
    expect(list.toList(), [1]);
  });

  test('collections: an observer change during undo keeps history order', () {
    // The observer hears of the undo before the history does; its change
    // is recorded after the undone step, not before it.
    final list = ListCell<int>.undoable();
    list.add(1);
    list.add(2);
    final fixer = _Fixer(list);
    Lucia.addObserver(fixer);
    addTearDown(() => Lucia.removeObserver(fixer));
    list.undo();
    expect(list.toList(), [1, 100]);
    expect(list.canRedo, isFalse);
    list.undo();
    expect(list.toList(), [1]);
    list.undo();
    expect(list.toList(), <int>[]);
  });
}
