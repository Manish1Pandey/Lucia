// Test harness: the Dart team's AnalysisRuleTest, with small stand-ins for
// lucia, flutter_lucia and flutter (same package names, so the rules'
// package checks apply).
// ignore_for_file: implementation_imports
import 'package:analysis_server_plugin/edit/fix/dart_fix_context.dart';
import 'package:analysis_server_plugin/src/correction/dart_change_workspace.dart';
import 'package:analysis_server_plugin/src/correction/fix_generators.dart';
import 'package:analysis_server_plugin/src/correction/fix_processor.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer/instrumentation/service.dart';
import 'package:analyzer_plugin/protocol/protocol_common.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:test/test.dart';

const luciaMock = r'''
library;
import 'dart:async';
import 'dart:collection';
abstract interface class Disposable { void dispose(); }
abstract interface class Readable<T> implements Disposable {
  T get state;
  T get peek;
  R select<R>(R Function(T state) selector);
}
abstract class _StoreCore<T> implements Readable<T> {
  _StoreCore(T initial) : _value = initial;
  T _value;
  @override
  T get state => _value;
  @override
  T get peek => _value;
  @override
  R select<R>(R Function(T state) selector) => selector(_value);
  void set(T value) => _value = value;
  R action<R>(String name, R Function() body) => body();
  void effect(void Function() body) => body();
  Future<void> restartable(Function key, Future<void> Function() body) =>
      body();
  @protected
  Future<void> debounced(
    Function key,
    Duration duration,
    FutureOr<void> Function() body,
  ) async => body();
  @override
  void dispose() {}
}
abstract class Store<T> extends _StoreCore<T> {
  Store(super.initial);
  void update(T Function(T) change) => set(change(_value));
}
final class Cell<T> extends Store<T> {
  Cell(super.initial, {String? label, bool Function(T, T)? equals});
  T get value => state;
  set value(T v) => set(v);
}
final class LeanIntCell implements Readable<int> {
  LeanIntCell(int initial, {bool alwaysNotify = false}) : value = initial;
  int value;
  @override
  int get state => value;
  @override
  int get peek => value;
  @override
  R select<R>(R Function(int state) selector) => selector(value);
  @override
  void dispose() {}
}
extension CellOf<T> on T {
  Cell<T> get cell => Cell<T>(this);
}
mixin _InPlace<T> on _StoreCore<T> {
  @override
  T get state => _value;
  @override
  T get peek => _value;
}
final class ListCell<E> extends Store<List<E>>
    with ListMixin<E>, _InPlace<List<E>> {
  ListCell([Iterable<E> initial = const []]) : super(List<E>.of(initial));
  @override
  int get length => _value.length;
  @override
  set length(int n) => _value.length = n;
  @override
  E operator [](int i) => _value[i];
  @override
  void operator []=(int i, E v) => _value[i] = v;
  @override
  void add(E e) => _value.add(e);
  // Not in the test SDK's ListMixin.
  void insertAll(int index, Iterable<E> iterable) {}
  void setAll(int index, Iterable<E> iterable) {}
  void setRange(int start, int end, Iterable<E> iterable, [int skip = 0]) {}
  void replaceRange(int start, int end, Iterable<E> replacements) {}
}
final class SetCell<E> extends Store<Set<E>>
    with SetMixin<E>, _InPlace<Set<E>> {
  SetCell([Iterable<E> initial = const []]) : super(Set<E>.of(initial));
  @override
  int get length => _value.length;
  @override
  Iterator<E> get iterator => _value.iterator;
  @override
  bool contains(Object? e) => _value.contains(e);
  @override
  E? lookup(Object? e) => _value.lookup(e);
  @override
  bool add(E e) => _value.add(e);
  @override
  bool remove(Object? e) => _value.remove(e);
  @override
  Set<E> toSet() => _value.toSet();
}
final class MapCell<K, V> extends _StoreCore<Map<K, V>>
    with MapMixin<K, V>, _InPlace<Map<K, V>> {
  MapCell([Map<K, V> initial = const {}]) : super(Map<K, V>.of(initial));
  @override
  V? operator [](Object? key) => _value[key];
  @override
  void operator []=(K key, V value) => _value[key] = value;
  @override
  V? remove(Object? key) => _value.remove(key);
  @override
  void clear() => _value.clear();
  @override
  Iterable<K> get keys => _value.keys;
}
final class Derived<T> implements Readable<T> {
  Derived(this._compute);
  final T Function() _compute;
  @override
  T get state => _compute();
  @override
  T get peek => _compute();
  @override
  R select<R>(R Function(T state) selector) => selector(_compute());
  @override
  void dispose() {}
}
sealed class Async<T> { const Async(); }
final class AsyncLoading<T> extends Async<T> { const AsyncLoading(); }
final class AsyncData<T> extends Async<T> {
  const AsyncData(this.value);
  final T value;
}
abstract class AsyncStore<T> extends Store<Async<T>> {
  AsyncStore() : super(AsyncLoading<T>());
  AsyncStore.data(T value) : super(AsyncData<T>(value));
  @protected
  Future<void> load(FutureOr<T> Function() fetch) async {}
}
final class AsyncCell<T> extends AsyncStore<T> {
  AsyncCell();
  AsyncCell.data(super.value) : super.data();
  @override
  Future<void> load(FutureOr<T> Function() fetch) => super.load(fetch);
  Future<void> loadDebounced(Duration wait, FutureOr<T> Function() fetch) =>
      debounced(loadDebounced, wait, () => load(fetch));
  Future<void> reload() async {}
  @override
  void set(Async<T> value) => super.set(value);
}
final class StoreRef<T extends Object> {
  StoreRef(this.create);
  final T Function() create;
  T get instance => create();
  T read() => instance;
  static StoreFamilyRef<K, T> family<K, T extends Object>(
    T Function(K) create,
  ) => StoreFamilyRef<K, T>();
}
final class StoreFamilyRef<K, T extends Object> {
  StoreRef<T> call(K key) => throw UnimplementedError();
}
class _Protected { const _Protected(); }
const protected = _Protected();
''';

/// A package with its own `protected` constant, which is not Lucia's.
const fakeProtectedMock = r'''
library;
class _Protected { const _Protected(); }
const protected = _Protected();
''';

const flutterMock = r'''
library;
class BuildContext {}
abstract class Widget { const Widget(); }
abstract class StatelessWidget extends Widget {
  const StatelessWidget();
  Widget build(BuildContext context);
}
abstract class StatefulWidget extends Widget { const StatefulWidget(); }
abstract class State<T extends StatefulWidget> {
  void initState() {}
  void dispose() {}
  Widget build(BuildContext context);
}
class SizedBox extends Widget { const SizedBox(); }
class Text extends Widget {
  const Text(String data, {Object? key, Object? style, int? maxLines, String? semanticsIdentifier});
}
class Column extends Widget { const Column({List<Widget> children = const []}); }
class Builder extends Widget {
  const Builder({required this.builder});
  final Widget Function(BuildContext context) builder;
}
class TextButton extends Widget {
  const TextButton({this.onPressed, required this.child});
  final void Function()? onPressed;
  final Widget child;
}
class ListView extends Widget {
  const ListView.builder({required Widget Function(BuildContext, int) itemBuilder});
}
''';

const flutterLuciaMock = r'''
library;
import 'package:flutter/widgets.dart';
export 'package:lucia/lucia.dart';
extension LuciaContext on BuildContext {
  T of<T extends Object>([Object? key]) => throw StateError('no scope');
}
class Watch extends Widget {
  const Watch(this.builder, {Object? key});
  final Widget Function(BuildContext context) builder;
}
class WatchText extends Widget {
  const WatchText(this.text, {Object? key, Object? style, int? maxLines});
  final String Function() text;
}
class React<T> extends Widget {
  const React({required this.watch, required this.then, required this.child});
  final T Function(BuildContext context) watch;
  final void Function(BuildContext context, T value) then;
  final Widget child;
}
class Scope extends Widget {
  const Scope({required this.create, required this.child});
  const Scope.value({required List<Object> values, required this.child})
      : create = const [];
  final List<Function> create;
  final Widget child;
  static T read<T extends Object>() => throw StateError('outside');
  static Widget watch<T extends Object>(
    T Function() create,
    Widget Function(T value) builder,
  ) => Scope(create: [create], child: builder(create()));
}
''';

/// One rule's test case: the rule, the stand-in packages, and helpers.
class LuciaRuleTest extends AnalysisRuleTest {
  LuciaRuleTest(this._rule);
  final AbstractAnalysisRule _rule;

  /// Analyse the code at this path of the test package instead of lib/.
  String? fileInPackage;

  @override
  String get testFilePath => fileInPackage == null
      ? super.testFilePath
      : '$testPackageRootPath/$fileInPackage';

  @override
  void setUp() {
    rule = _rule;
    newPackage('lucia').addFile('lib/lucia.dart', luciaMock);
    newPackage('flutter').addFile('lib/widgets.dart', flutterMock);
    newPackage('flutter_lucia')
        .addFile('lib/flutter_lucia.dart', flutterLuciaMock);
    newPackage('fake').addFile('lib/fake.dart', fakeProtectedMock);
    super.setUp();
  }

  /// Applies the quick fix [generator] for [code] to the diagnostic in the
  /// last analysed file and returns the edited source.
  Future<String> applyFix(
    LintCode code,
    ProducerGenerator generator,
    String source,
  ) async {
    registeredFixGenerators.lintProducers.clear();
    registeredFixGenerators.registerFixForLint(code, generator);
    final library = await result.session.getResolvedLibraryContaining(
      result.path,
    ) as ResolvedLibraryResult;
    final diagnostic = result.diagnostics.firstWhere(
      (d) => d.diagnosticCode == code,
    );
    final fixes = await computeFixes(
      DartFixContext(
        instrumentationService: InstrumentationService.NULL_SERVICE,
        workspace: DartChangeWorkspace([result.session]),
        libraryResult: library,
        unitResult: result,
        error: diagnostic,
      ),
    );
    expect(fixes, hasLength(1), reason: 'one fix offered');
    final edits = fixes.single.change.edits.single.edits;
    return SourceEdit.applySequence(source, edits);
  }
}

/// Runs [body] as a test of [rule].
void ruleTest(
  String description,
  AbstractAnalysisRule Function() rule,
  Future<void> Function(LuciaRuleTest t) body,
) {
  test(description, () async {
    final t = LuciaRuleTest(rule());
    t.setUp();
    try {
      await body(t);
    } finally {
      await t.tearDown();
    }
  });
}

/// The offset of [part] in [source] (must occur once).
int at(String source, String part) {
  final index = source.indexOf(part);
  if (index < 0 || source.indexOf(part, index + 1) >= 0) {
    throw ArgumentError('"$part" must occur exactly once');
  }
  return index;
}
