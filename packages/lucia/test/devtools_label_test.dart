// FR-33: store labels (shown in DevTools) and the method names a Cell
// changed from app code is reported with.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

import 'support.dart';

class CartStore extends Store<List<String>> {
  CartStore() : super(const [], label: 'cart');
  void add(String item) => set([...state, item]);
}

class PlainStore extends Store<int> {
  PlainStore() : super(0);
}

class NamedStore extends Store<int> {
  NamedStore() : super(0);

  @override
  String? get label => 'named';
}

/// A store whose method changes a cell: the method's name wins.
class FormStore extends Store<int> {
  FormStore(this.field) : super(0);
  final Cell<String> field;
  void clear() => field.set('');
}

void main() {
  late RecordingObserver observer;

  setUp(() => Lucia.observer = observer = RecordingObserver());
  tearDown(() => Lucia.observer = null);

  group('label', () {
    test('null unless given', () {
      expect(PlainStore().label, isNull);
      expect(Cell(0).label, isNull);
    });

    test('given in the constructor: Store, Cell, async stores, Mutation', () {
      expect(CartStore().label, 'cart');
      expect(Cell(0, label: 'count').label, 'count');
      expect(AsyncCell<int>(label: 'user').label, 'user');
      expect(AsyncCell<int>.data(1, label: 'data').label, 'data');
      expect(Mutation<int>(label: 'pay').label, 'pay');
    });

    test('set later, changed and cleared; collection cells too', () {
      final ids = ListCell<int>()..label = 'ids';
      final tags = SetCell<String>()..label = 'tags';
      final prices = MapCell<String, int>()..label = 'prices';
      expect([ids.label, tags.label, prices.label], ['ids', 'tags', 'prices']);
      ids.label = 'other';
      expect(ids.label, 'other');
      ids.label = null;
      expect(ids.label, isNull);
    });

    test('a store class may override the getter', () {
      expect(NamedStore().label, 'named');
    });

    test('a label is per store, not per type', () {
      final a = Cell(0, label: 'a');
      final b = Cell(0, label: 'b');
      final c = Cell(0);
      expect([a.label, b.label, c.label], ['a', 'b', null]);
    });
  });

  group('Cell changed from app code', () {
    test('set and value= are reported as set, update as update', () {
      final count = Cell(1);
      count.set(2);
      count.value = 3;
      count.value++;
      count.update((v) => v * 10);
      expect(observer.methods, ['set', 'set', 'set', 'update']);
      expect(count.state, 40);
    });

    test('a store method changing the cell is reported under its name', () {
      final field = Cell('x');
      FormStore(field).clear();
      expect(observer.methods, ['clear']);
    });

    test('an action name wins', () {
      final count = Cell(0);
      Lucia.action('reset', () => count.set(5));
      expect(observer.methods, ['reset']);
    });

    test('an error in update is reported as update', () {
      final count = Cell(0);
      expect(
        () => count.update((_) => throw StateError('boom')),
        throwsStateError,
      );
      expect(observer.errors.single.$1, 'update');
    });

    test('names off: <off>, as for every store', () {
      final saved = Lucia.captureMethodNames;
      addTearDown(() => Lucia.captureMethodNames = saved);
      Lucia.captureMethodNames = false;
      Cell(0).set(1);
      expect(observer.methods, ['<off>']);
    });

    test('a plain store changed from outside any method stays <unknown>', () {
      final cart = CartStore();
      // ignore: lucia_protected_member, invalid_use_of_protected_member
      cart.set(['x']);
      expect(observer.methods, ['<unknown>']);
    });
  });
}
