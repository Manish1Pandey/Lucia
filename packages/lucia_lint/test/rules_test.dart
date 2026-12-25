import 'package:lucia_lint/main.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('lucia_state_mutated', () {
    const source = r'''
import 'package:lucia/lucia.dart';
class Cart extends Store<List<int>> {
  Cart() : super([]);
  void bad(int x) { state.add(x); }
  void badIndex() { state[0] = 1; }
  void good(int x) => set([...state, x]);
}
class Profile { int age = 0; }
class Who extends Store<Profile> {
  Who() : super(Profile());
  void birthday() { state.age++; }
  void rename() { state.age = 3; }
}
void outside(Cart cart) { cart.state.clear(); }
void notLucia(List<int> state) { state.add(1); }
''';

    ruleTest('flags in-place changes, not replacements', StateMutated.new, (
      t,
    ) async {
      await t.assertDiagnostics(source, [
        t.lint(at(source, 'state.add(x)'), 'state.add(x)'.length),
        t.lint(at(source, 'state[0] = 1'), 'state[0] = 1'.length),
        t.lint(at(source, 'state.age++'), 'state.age++'.length),
        t.lint(at(source, 'state.age = 3'), 'state.age = 3'.length),
        t.lint(at(source, 'cart.state.clear()'), 'cart.state.clear()'.length),
      ]);
    });

    ruleTest('fix: state.add(x) becomes set([...state, x])', StateMutated.new, (
      t,
    ) async {
      const code = r'''
import 'package:lucia/lucia.dart';
class Cart extends Store<List<int>> {
  Cart() : super([]);
  void bad(int x) { state.add(x); }
}
''';
      await t.assertDiagnostics(code, [
        t.lint(at(code, 'state.add(x)'), 'state.add(x)'.length),
      ]);
      final fixed = await t.applyFix(
        StateMutated.code,
        ReplaceAddWithSet.new,
        code,
      );
      expect(fixed, contains('void bad(int x) { set([...state, x]); }'));
    });

    ruleTest('no fix for a cascade state..add(x)', StateMutated.new, (t) async {
      const code = r'''
import 'package:lucia/lucia.dart';
class Cart extends Store<List<int>> {
  Cart() : super([]);
  void bad(int x) { state..add(x); }
}
''';
      await t.assertDiagnostics(code, [
        t.lint(at(code, '..add(x)'), '..add(x)'.length),
      ]);
      expect(await t.countFixes(StateMutated.code, ReplaceAddWithSet.new), 0);
    });
  });

  group('lucia_store_ref_not_top_level', () {
    const source = r'''
import 'package:lucia/lucia.dart';
class Cart extends Store<int> { Cart() : super(0); }
final cart = StoreRef(Cart.new);
final products = StoreRef.family((int id) => Cart());
class Holder {
  static final shared = StoreRef(Cart.new);
  final perInstance = StoreRef(Cart.new);
}
void build() {
  final local = StoreRef(Cart.new);
  final fam = StoreRef.family((int id) => Cart());
}
''';

    ruleTest(
      'flags refs made per call or per instance',
      StoreRefNotTopLevel.new,
      (t) async {
        await t.assertDiagnostics(source, [
          t.lint(
            at(source, 'StoreRef(Cart.new);\n}\nvoid'),
            'StoreRef(Cart.new)'.length,
          ),
          t.lint(
            at(source, 'StoreRef(Cart.new);\n  final fam'),
            'StoreRef(Cart.new)'.length,
          ),
          t.lint(
            at(source, 'StoreRef.family((int id) => Cart());\n}'),
            'StoreRef.family((int id) => Cart())'.length,
          ),
        ]);
      },
    );
  });

  group('precision (real-code review)', () {
    ruleTest(
      'a cell state change gets the read-only-view message',
      StateMutated.new,
      (t) async {
        const code = r'''
import 'package:lucia/lucia.dart';
void f(ListCell<int> items, Cell<List<int>> plain) {
  items.state.add(1);
  plain.state.add(1);
}
''';
        await t.assertDiagnostics(code, [
          t.lint(
            at(code, 'items.state.add(1)'),
            'items.state.add(1)'.length,
            messageContainsAll: ['read-only view'],
          ),
          t.lint(
            at(code, 'plain.state.add(1)'),
            'plain.state.add(1)'.length,
            messageContainsAll: ['nothing is notified'],
          ),
        ]);
      },
    );

    for (final path in ['test/cart_test.dart', 'integration_test/app.dart']) {
      ruleTest(
        'refs made inside tests are fine ($path)',
        StoreRefNotTopLevel.new,
        (t) async {
          t.fileInPackage = path;
          await t.assertNoDiagnostics(r'''
import 'package:lucia/lucia.dart';
class Cart extends Store<int> { Cart() : super(0); }
void main() {
  final ref = StoreRef(Cart.new);
}
''');
        },
      );
    }

    // The test package itself sits in /home/test: only folders inside the
    // package make code test code, so a bin/ file there is still checked.
    ruleTest(
      'refs outside test folders are checked when the package sits in test/',
      StoreRefNotTopLevel.new,
      (t) async {
        t.fileInPackage = 'bin/main.dart';
        expect(t.testPackageRootPath, contains('/test'));
        const code = r'''
import 'package:lucia/lucia.dart';
class Cart extends Store<int> { Cart() : super(0); }
void main() {
  final ref = StoreRef(Cart.new);
}
''';
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'StoreRef(Cart.new)'), 'StoreRef(Cart.new)'.length),
        ]);
      },
    );
  });

  group('lucia_scope_read_outside_factory', () {
    const source = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
class Auth extends Store<int> { Auth() : super(0); }
class Cart extends Store<int> {
  Cart(this.auth) : super(0);
  Cart.fromScope() : auth = Scope.read(), super(0);
  final Auth auth;
}
class Page extends StatelessWidget {
  const Page();
  @override
  Widget build(BuildContext context) {
    final Auth auth = Scope.read();
    return Scope(create: [() => Cart(Scope.read())], child: const SizedBox());
  }
}
Widget header() {
  final Auth a = Scope.read();
  return const SizedBox();
}
Cart makeCart() => Cart(Scope.read());
''';

    ruleTest(
      'flags widget code, not factories or constructors',
      ScopeReadOutsideFactory.new,
      (t) async {
        await t.assertDiagnostics(source, [
          t.lint(
            at(source, 'Scope.read();\n    return'),
            'Scope.read()'.length,
          ),
          t.lint(
            at(source, 'Scope.read();\n  return const'),
            'Scope.read()'.length,
          ),
        ]);
      },
    );
  });

  group('lucia_store_not_disposed', () {
    const source = r'''
import 'package:flutter/widgets.dart';
import 'package:lucia/lucia.dart';
class Counter extends Store<int> { Counter() : super(0); }
class Page extends StatefulWidget { const Page(); }
class _PageState extends State<Page> {
  final kept = Counter();
  final leaked = Counter();
  final viaHelper = Counter();
  final viaCascade = Counter();
  late Counter later;
  Counter? assigned;
  late Counter self;
  @override
  void initState() {
    later = Counter();
    assigned = Counter();
    this.self = Counter();
  }
  void _cleanUp() => viaHelper.dispose();
  @override
  void dispose() {
    kept.dispose();
    assigned?.dispose();
    viaCascade..dispose();
    this.self.dispose();
    _cleanUp();
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
''';

    ruleTest(
      'flags stores a State creates and never disposes',
      StoreNotDisposed.new,
      (t) async {
        await t.assertDiagnostics(source, [
          t.lint(at(source, 'leaked = Counter()'), 'leaked = Counter()'.length),
          t.lint(at(source, 'later = Counter()'), 'later = Counter()'.length),
        ]);
      },
    );
  });

  group('lucia_change_outside_action (opt-in)', () {
    const source = r'''
import 'package:lucia/lucia.dart';
class Counter extends Store<int> {
  Counter() : super(0) {
    effect(() => set(1));
  }
  void plus() => set(state + 1);
  void named() => action('named', () => set(state + 1));
  Future<void> search() => restartable(search, () async => set(2));
  void viaUpdate() { update((s) => s + 1); }
}
void outside(Cell<int> cell) => cell.set(1);
''';

    ruleTest(
      'flags store changes outside action, effect and once',
      ChangeOutsideAction.new,
      (t) async {
        await t.assertDiagnostics(source, [
          t.lint(at(source, 'set(state + 1);\n  void named'), 3),
          t.lint(at(source, 'restartable(search'), 'restartable'.length),
          t.lint(at(source, 'update((s)'), 'update'.length),
        ]);
      },
    );

    ruleTest(
      'fix: wraps an expression body in action',
      ChangeOutsideAction.new,
      (t) async {
        const code = r'''
import 'package:lucia/lucia.dart';
class Counter extends Store<int> {
  Counter() : super(0);
  void plus() => set(state + 1);
}
''';
        await t.assertDiagnostics(code, [t.lint(at(code, 'set(state'), 3)]);
        final fixed = await t.applyFix(
          ChangeOutsideAction.code,
          WrapInAction.new,
          code,
        );
        expect(
          fixed,
          contains("void plus() => action('plus', () => set(state + 1));"),
        );
      },
    );

    ruleTest('leaves a method torn off into action', ChangeOutsideAction.new, (
      t,
    ) async {
      const code = r'''
import 'package:lucia/lucia.dart';
class Counter extends Store<int> {
  Counter() : super(0);
  int save() => action('save', _save);
  int _save() { set(1); return 1; }
  void reset() => action('reset', this._reset);
  void _reset() => set(0);
  void notWrapped() => _bad();
  void _bad() => set(2);
  int both() => action('both', _both);
  void direct() => _both();
  int _both() { set(3); return 3; }
}
''';
      await t.assertDiagnostics(code, [
        t.lint(at(code, 'set(2)'), 3),
        t.lint(at(code, 'set(3)'), 3),
      ]);
    });

    ruleTest(
      'a doc comment naming the torn-off method keeps the exemption',
      ChangeOutsideAction.new,
      (t) async {
        await t.assertNoDiagnostics(r'''
import 'package:lucia/lucia.dart';
class Counter extends Store<int> {
  Counter() : super(0);
  /// Runs [_save] as an action.
  int save() => action('save', _save);
  int _save() { set(1); return 1; }
}
''');
      },
    );

    ruleTest(
      'still flags a torn-off method that also runs outside the action',
      ChangeOutsideAction.new,
      (t) async {
        const code = r'''
import 'package:lucia/lucia.dart';
class S extends Store<int> {
  S(Stream<void> ticks) : super(0) {
    ticks.listen(_tick);
  }
  void reset() => set(0);
  void later() => action('reset', reset);
  void again() => action('again', _tick);
  void _tick([void _]) => set(1);
  void go() => action('go', _go);
  void _go() => set(2);
  void m() { final f = _go; f(); }
  void viaOther() => action('o', _other);
  void _other() => set(3);
}
void outside(S s) { s.reset(); }
void inFile(S s) { s._other(); }
''';
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'set(0)'), 3),
          t.lint(at(code, 'set(1)'), 3),
          t.lint(at(code, 'set(2)'), 3),
          t.lint(at(code, 'set(3)'), 3),
        ]);
      },
    );

    ruleTest(
      'fix: an async body gets an async closure',
      ChangeOutsideAction.new,
      (t) async {
        const code = r'''
import 'package:lucia/lucia.dart';
class Counter extends Store<int> {
  Counter() : super(0);
  Future<int> fetch() async => 1;
  Future<void> load() async => set(await fetch());
}
''';
        await t.assertDiagnostics(code, [t.lint(at(code, 'set(await'), 3)]);
        final fixed = await t.applyFix(
          ChangeOutsideAction.code,
          WrapInAction.new,
          code,
        );
        expect(
          fixed,
          contains(
            "load() async => action('load', () async => set(await fetch()));",
          ),
        );
      },
    );

    ruleTest(r'fix: escapes $ in the action name', ChangeOutsideAction.new, (
      t,
    ) async {
      const code = r'''
import 'package:lucia/lucia.dart';
class Counter extends Store<int> {
  Counter() : super(0);
  void $reset() => set(0);
}
''';
      await t.assertDiagnostics(code, [t.lint(at(code, 'set(0)'), 3)]);
      final fixed = await t.applyFix(
        ChangeOutsideAction.code,
        WrapInAction.new,
        code,
      );
      expect(
        fixed,
        contains(r"void $reset() => action('\$reset', () => set(0));"),
      );
    });
  });

  group('lucia_protected_member', () {
    // The declaring library: uses inside it are always allowed.
    const base = r'''
import 'package:lucia/lucia.dart';
import 'package:lucia/lucia.dart' as lucia;
import 'package:fake/fake.dart' as fake;
class Base {
  @protected
  void hook() {}
  @protected
  int count = 0;
  @protected
  int get total => 0;
  @lucia.protected
  void prefixed() {}
  @protected
  static void staticHook() {}
  @fake.protected
  void notLucia() {}
  void open() {}
}
void sameLibrary(Base b) { b.hook(); b.count++; }
''';

    void addBase(LuciaRuleTest t) =>
        t.newFile('${t.testPackageRootPath}/lib/base.dart', base);

    ruleTest(
      'allowed in subclasses, mixins on it and its library',
      ProtectedMember.new,
      (t) async {
        addBase(t);
        await t.assertNoDiagnostics(r'''
import 'base.dart';
class Sub extends Base {
  void run(Base other) {
    hook();
    super.hook();
    this.count++;
    count = total;
    other.hook();
    other.prefixed();
    Base.staticHook();
    final f = other.hook;
    if (other case Base(total: var t)) {}
  }
  static void viaStatic(Base b) => b.hook();
}
class Leaf extends Sub {
  void leaf() => hook();
}
mixin Helper on Base {
  void help() => hook();
}
class Faked implements Base {
  @override
  int count = 0;
  @override
  int get total => count;
  @override
  void hook() {}
  @override
  void prefixed() {}
  @override
  void notLucia() {}
  @override
  void open() {}
  void use(Base b) => b.hook();
}
void outside(Base b) {
  b.open();
  b.notLucia();
}
''');
        await t.assertNoDiagnostics(base);
      },
    );

    ruleTest(
      'flags uses outside the class and its subtypes',
      ProtectedMember.new,
      (t) async {
        addBase(t);
        const code = r'''
import 'base.dart';
void outside(Base b) {
  b.hook();
  b.count = 1;
  b.count += 2;
  print(b.total);
  final tearOff = b.hook;
  b.prefixed();
  Base.staticHook();
  if (b case Base(total: var t)) {}
}
class Unrelated {
  void use(Base b) => b.hook();
}
extension OnBase on Base {
  void viaExtension() => hook();
}
''';
        int name(String part, String member) =>
            at(code, part) + part.indexOf(member);
        await t.assertDiagnostics(code, [
          t.lint(name('b.hook();\n  b.count', 'hook'), 4),
          t.lint(name('b.count = 1', 'count'), 5),
          t.lint(name('b.count += 2', 'count'), 5),
          t.lint(name('b.total)', 'total'), 5),
          t.lint(name('tearOff = b.hook', 'hook'), 4),
          t.lint(name('b.prefixed()', 'prefixed'), 8),
          t.lint(name('Base.staticHook()', 'staticHook'), 10),
          t.lint(name('Base(total:', 'total'), 5),
          t.lint(name('=> b.hook()', 'hook'), 4),
          t.lint(name('=> hook()', 'hook'), 4),
        ]);
      },
    );

    ruleTest(
      'extension members on a class type are protected for that class',
      ProtectedMember.new,
      (t) async {
        addBase(t);
        t.newFile('${t.testPackageRootPath}/lib/fields.dart', r'''
import 'package:lucia/lucia.dart';
import 'base.dart';
extension Fields<S extends Base> on S {
  @protected
  int field() => 0;
}
extension Plain on Base {
  @protected
  int plain() => 0;
}
''');
        const code = r'''
import 'base.dart';
import 'fields.dart';
class Sub extends Base {
  late final a = field();
  int b() => plain() + this.field();
}
void outside(Base b) {
  b.field();
  b.plain();
}
''';
        await t.assertDiagnostics(code, [
          t.lint(at(code, 'field();\n  b.plain'), 5),
          t.lint(at(code, 'plain();\n}'), 5),
        ]);
      },
    );

    ruleTest('test files get no exemption', ProtectedMember.new, (t) async {
      addBase(t);
      t.fileInPackage = 'test/base_test.dart';
      const code = r'''
import 'package:test/base.dart';
void main() { Base().hook(); }
''';
      await t.assertDiagnostics(code, [t.lint(at(code, 'hook()'), 4)]);
    });
  });

  group('lucia_derived_returns_view', () {
    const source = r'''
import 'package:lucia/lucia.dart';
final items = ListCell<int>();
final tags = SetCell<String>();
final prices = MapCell<String, int>();
final plain = Cell<List<int>>([]);
final a = Derived(() => items.state);
final b = Derived(() => items);
final c = Derived(() => tags.peek);
final d = Derived(() {
  if (items.isEmpty) return prices.state;
  return prices;
});
final okCopy = Derived(() => items.toList());
final okCount = Derived(() => items.length);
final okFiltered = Derived(() => items.where((i) => i > 0).toList());
final okPlain = Derived(() => plain.state);
final okNested = Derived(() => () => items.state);
''';

    ruleTest(
      'flags a collection cell or its view returned unchanged',
      DerivedReturnsView.new,
      (t) async {
        await t.assertDiagnostics(source, [
          t.lint(
            at(source, 'items.state);\nfinal b'),
            'items.state'.length,
            messageContainsAll: ['live view'],
          ),
          t.lint(
            at(source, 'items);'),
            'items'.length,
            messageContainsAll: ['live cell'],
          ),
          t.lint(at(source, 'tags.peek'), 'tags.peek'.length),
          t.lint(at(source, 'prices.state;'), 'prices.state'.length),
          t.lint(at(source, 'prices;'), 'prices'.length),
        ]);
      },
    );

    for (final (from, to) in [
      ('Derived(() => items.state)', 'Derived(() => items.state.toList())'),
      ('Derived(() => tags)', 'Derived(() => tags.toSet())'),
      ('Derived(() => prices.state)', 'Derived(() => Map.of(prices.state))'),
    ]) {
      ruleTest('fix: $from becomes $to', DerivedReturnsView.new, (t) async {
        final code =
            '''
import 'package:lucia/lucia.dart';
final items = ListCell<int>();
final tags = SetCell<String>();
final prices = MapCell<String, int>();
final view = $from;
''';
        final returned = from.substring(
          from.indexOf('=> ') + 3,
          from.length - 1,
        );
        await t.assertDiagnostics(code, [
          t.lint(at(code, '=> $returned)') + 3, returned.length),
        ]);
        final fixed = await t.applyFix(
          DerivedReturnsView.code,
          ReturnCopy.new,
          code,
        );
        expect(fixed, contains('final view = $to;'));
      });
    }
  });

  group('lucia_collection_self_alias', () {
    const source = r'''
import 'package:lucia/lucia.dart';
class Holder { final items = ListCell<int>(); }
void f(ListCell<int> items, ListCell<int> other, Holder h, Holder h2) {
  items.addAll(items);
  items.insertAll(0, items.state);
  items.setAll(0, items.peek);
  items.setRange(0, 1, items);
  items.replaceRange(0, 1, (items));
  h.items.addAll(h.items.state);
  items..addAll(items);
  items.addAll(other);
  items.addAll(items.toList());
  items.addAll(items.where((i) => i > 0));
  h.items.addAll(h2.items);
  other.insertAll(0, items.state);
}
void sets(SetCell<int> s, MapCell<int, int> m) {
  s.addAll(s);
  m.addAll(m);
}
''';

    ruleTest(
      'flags a ListCell bulk change reading from itself',
      CollectionSelfAlias.new,
      (t) async {
        await t.assertDiagnostics(source, [
          t.lint(at(source, 'items);\n  items.insertAll'), 'items'.length),
          t.lint(
            at(source, 'items.state);\n  items.setAll'),
            'items.state'.length,
          ),
          t.lint(at(source, 'items.peek'), 'items.peek'.length),
          t.lint(at(source, 'items);\n  items.replaceRange'), 'items'.length),
          t.lint(at(source, '(items));'), '(items)'.length),
          t.lint(at(source, 'h.items.state'), 'h.items.state'.length),
          t.lint(at(source, 'items);\n  items.addAll(other)'), 'items'.length),
        ]);
      },
    );
  });

  group('lucia_async_cell_unawaited_in_test (info)', () {
    const source = r'''
import 'package:lucia/lucia.dart';
void expect(Object? actual, Object? matcher) {}
Future<void> pumpEventQueue() async {}
Future<int> fetch() async => 1;
Future<void> bad() async {
  final cell = AsyncCell<int>();
  cell.load(fetch);
  expect(cell.state, 1);
}
Future<void> badReload(AsyncCell<int> cell) async {
  cell.reload();
  final x = 1;
  expect(cell.state.toString(), '1');
}
Future<void> awaited(AsyncCell<int> cell) async {
  await cell.load(fetch);
  expect(cell.state, 1);
}
Future<void> pumped(AsyncCell<int> cell) async {
  cell.load(fetch);
  await pumpEventQueue();
  expect(cell.state, 1);
}
Future<void> loadingOnPurpose(AsyncCell<int> cell) async {
  cell.load(fetch);
  expect(cell.state, const AsyncLoading<int>());
}
Future<void> otherCell(AsyncCell<int> cell, Cell<int> c) async {
  cell.load(fetch);
  expect(c.state, 1);
}
''';

    ruleTest(
      'flags unawaited loads before an expect, in test files',
      AsyncCellUnawaitedInTest.new,
      (t) async {
        t.fileInPackage = 'test/cell_test.dart';
        await t.assertDiagnostics(source, [
          t.lint(
            at(
              source,
              'cell.load(fetch);\n  expect(cell.state, 1);\n}\n'
              'Future<void> badReload',
            ),
            'cell.load(fetch)'.length,
          ),
          t.lint(at(source, 'cell.reload()'), 'cell.reload()'.length),
        ]);
      },
    );

    ruleTest('ignores code outside tests', AsyncCellUnawaitedInTest.new, (
      t,
    ) async {
      await t.assertNoDiagnostics(source);
    });
  });

  group('lucia_scope_create_instance', () {
    const source = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
class Cart extends Store<int> { Cart() : super(0); }
final cartRef = StoreRef(Cart.new);
final carts = StoreRef.family((int id) => Cart());
final shared = Cart();
Cart get fresh => Cart();
Widget page(Cart existing) {
  final local = Cart();
  return Scope(
    create: [
      () => cartRef.instance,
      () => cartRef.read(),
      () => carts(1).instance,
      () => existing,
      () => shared,
      () { return local; },
      Cart.new,
      () => Cart(),
      () => fresh,
      () => Scope.read<Cart>(),
      (int id) => existing,
    ],
    child: Scope.value(values: [existing, shared], child: const SizedBox()),
  );
}
Widget watched(Cart existing) => Scope.watch(() => existing, (c) => const SizedBox());
''';

    ruleTest(
      'flags factories returning a store they do not create',
      ScopeCreateInstance.new,
      (t) async {
        await t.assertDiagnostics(source, [
          t.lint(at(source, 'cartRef.instance'), 'cartRef.instance'.length),
          t.lint(at(source, 'cartRef.read()'), 'cartRef.read()'.length),
          t.lint(at(source, 'carts(1).instance'), 'carts(1).instance'.length),
          t.lint(
            at(source, 'existing,\n      () => shared'),
            'existing'.length,
          ),
          t.lint(at(source, 'shared,\n'), 'shared'.length),
          t.lint(at(source, 'local;'), 'local'.length),
          t.lint(at(source, 'existing, (c)'), 'existing'.length),
        ]);
      },
    );
  });

  group('lucia_debounce_without_dispose (info)', () {
    const source = r'''
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:lucia/lucia.dart';
class Search extends Store<String> {
  Search() : super('');
  void query(String q) => set(q);
}
final results = AsyncCell<int>();
Future<int> fetch() async => 1;
class Page extends StatefulWidget { const Page(); }
class _PageState extends State<Page> {
  final search = Search();
  Timer? _debounce;
  Timer? _other;
  Timer? _blink;
  Timer? _tearOff;
  void onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => search.query(q));
  }
  void onLoad() {
    _other?.cancel();
    _other = Timer(const Duration(milliseconds: 300), () {
      results.load(fetch);
    });
  }
  void onTearOff() {
    _tearOff?.cancel();
    _tearOff = Timer(const Duration(milliseconds: 300), results.reload);
  }
  void notLucia() {
    _blink?.cancel();
    _blink = Timer(const Duration(seconds: 1), () => print('blink'));
  }
  void oneShot() {
    Timer(const Duration(seconds: 1), () => search.query('x'));
  }
  @override
  Widget build(BuildContext context) => const SizedBox();
}
// The test SDK's Timer has no cancel().
extension on Timer { void cancel() {} }
class NotWidget {
  Timer? _t;
  final search = Search();
  void go() {
    _t?.cancel();
    _t = Timer(const Duration(seconds: 1), () => search.query('x'));
  }
}
''';

    ruleTest(
      'flags a cancelled Timer field that calls a store, in a State',
      DebounceWithoutDispose.new,
      (t) async {
        const timer = 'Timer(const Duration(milliseconds: 300), ';
        await t.assertDiagnostics(source, [
          t.lint(
            at(source, '$timer() => search'),
            '$timer() => search.query(q))'.length,
          ),
          t.lint(
            at(source, '$timer() {'),
            '$timer() {\n      results.load(fetch);\n    })'.length,
          ),
          t.lint(
            at(source, '${timer}results.reload'),
            '${timer}results.reload)'.length,
          ),
        ]);
      },
    );
  });
}
