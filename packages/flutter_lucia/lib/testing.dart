/// Test helpers for Lucia stores (FR-15, FR-28, FR-34): `storeTest`,
/// `pumpWithStores`, fake time, async matchers and
/// tester steps, plus all of `flutter_test`. Import it from test files
/// only; it comes with `flutter_lucia`, so an app adds no test package:
///
/// ```dart
/// import 'package:flutter_lucia/testing.dart';
/// ```
///
/// `package:lucia_test/lucia_test.dart` exports this same library.
/// Nothing here is part of `package:flutter_lucia/flutter_lucia.dart`, so
/// it adds nothing to a release build.
library;

import 'dart:async';
import 'dart:collection' show LinkedHashSet;

import 'package:lucia/lucia.dart';
// debugReplaceState lives beside the store internals on purpose: it is
// not exported from package:lucia, so app code cannot reach it.
// ignore: implementation_imports
import 'package:lucia/src/core.dart'
    show
        debugReplaceState,
        isLuciaStore,
        luciaOwnerOf,
        resetStoreRefsExcept,
        storeRefInstances;
import 'package:flutter_test/flutter_test.dart'
    as t
    show expect, setUp, tearDown, test, testWidgets;
import 'package:flutter_test/flutter_test.dart'
    show
        Description,
        Matcher,
        WidgetTester,
        addTearDown,
        find,
        findsOneWidget,
        wrapMatcher;
import 'flutter_lucia.dart' show RefOverride, Scope;
import 'src/child_stores.dart'
    show childStoreOwner, childStoreOwnerSerial, isChildOfOwnerBornBy;
import 'src/screen.dart' show isLuciaScreenStore;
import 'package:flutter/widgets.dart' show EditableText, Widget;

// Lucia's in-memory storage: values go through a JSON round trip, reads
// are synchronous, writes and deletes complete at once. Re-exported (not
// redefined) so a file importing both lucia and lucia_test sees one class.
export 'package:lucia/lucia.dart' show LuciaStorage, MemoryStorage;
// One import for a Lucia test file: test, testWidgets, expect and the rest
// of flutter_test come with it.
export 'package:flutter_test/flutter_test.dart';

/// `unawaited(future)`, for starting a load in a test without waiting.
export 'dart:async' show unawaited;

/// Defines a test that builds a store, runs [act], and checks the states it
/// emitted, in order. No widgets involved.
///
/// ```dart
/// storeTest('increments', build: CounterStore.new,
///     act: (s) => s.increment(), expect: [1]);
/// ```
///
/// - [expect] items may be values or matchers, e.g.
///   `isA<AsyncLoading<User>>()`.
/// - [seed] sets the starting state before [act]; it is not emitted
///   (FR-34). Only for stores (`Store` subclasses).
/// - [skip] leaves out that many emitted states before comparing (FR-34).
/// - [wait] waits this long after [act], for debounced or timed work
///   (FR-34).
/// - [errors], when given, is matched against the errors the store
///   reported to the observer (FR-28); [verify] runs last for any other
///   checks.
///
/// The store is disposed afterwards. When [Lucia.storage] is not set, a
/// fresh [MemoryStorage] is used for this test only, so stores with
/// `Persist` work without setup; an existing storage is left in place.
void storeTest<S extends Readable<Object?>>(
  String description, {
  required S Function() build,
  Object? Function()? seed,
  FutureOr<void> Function(S store)? act,
  Duration? wait,
  int skip = 0,
  required List<Object?> expect,
  List<Object?>? errors,
  FutureOr<void> Function(S store)? verify,
}) {
  t.test(
    description,
    () => runStoreTest(
      build: build,
      seed: seed,
      act: act,
      wait: wait,
      skip: skip,
      expect: expect,
      errors: errors,
      verify: verify,
    ),
  );
}

/// The body of [storeTest], runnable on its own. Throws a `TestFailure`
/// when a check fails. Kept public so Lucia can test it.
Future<void> runStoreTest<S extends Readable<Object?>>({
  required S Function() build,
  Object? Function()? seed,
  FutureOr<void> Function(S store)? act,
  Duration? wait,
  int skip = 0,
  required List<Object?> expect,
  List<Object?>? errors,
  FutureOr<void> Function(S store)? verify,
}) async {
  if (skip < 0) throw ArgumentError.value(skip, 'skip', 'must be >= 0');
  final previous = Lucia.observer;
  final recorder = _ErrorRecorder(previous);
  final installedStorage = Lucia.storage == null;
  if (installedStorage) Lucia.storage = MemoryStorage();
  Lucia.observer = recorder;
  final S store;
  try {
    store = build();
  } catch (_) {
    Lucia.observer = previous;
    if (installedStorage) Lucia.storage = null;
    rethrow;
  }
  final emitted = <Object?>[];
  void record() => emitted.add(store.peek);
  var bodyFailed = true;
  try {
    if (seed != null) {
      if (!isLuciaStore(store)) {
        throw ArgumentError('seed: works only for Store subclasses.');
      }
      debugReplaceState<Object?>(store, seed());
    }
    store.addListener(record);
    if (act != null) await act(store);
    await Future<void>.delayed(wait ?? Duration.zero);
    t.expect(emitted.skip(skip).toList(), expect, reason: 'emitted states');
    if (errors != null) {
      t.expect(recorder.errors, errors, reason: 'reported errors');
    }
    if (verify != null) await verify(store);
    bodyFailed = false;
  } finally {
    try {
      try {
        store.removeListener(record);
        store.dispose();
      } finally {
        // Saves are scheduled as microtasks: let the last ones reach the
        // temporary storage before it is removed.
        if (installedStorage) await Future<void>.value();
        Lucia.observer = previous;
        if (installedStorage) Lucia.storage = null;
      }
    } catch (_) {
      // Keep the first error: a failed check is more useful than the
      // dispose error that followed it.
      if (!bodyFailed) rethrow;
    }
  }
}

/// Gives every test in the enclosing file or group a fresh, empty
/// [MemoryStorage] as [Lucia.storage], and puts the previous storage back
/// after each test.
///
/// Not needed any more: while [Lucia.storage] is not set, every test
/// (`test`, `testWidgets`, [storeTest]) already saves to its own empty
/// in-memory storage, and a new store reads a saved value back at once:
///
/// ```dart
/// void main() {
///   test('settings survive a restart', () {
///     SettingsStore().setDark(true);
///     expect(SettingsStore().state.dark, isTrue);
///   });
/// }
/// ```
///
/// It still works as before, for test files that call it.
void useMemoryStorage() {
  LuciaStorage? previous;
  t.setUp(() {
    previous = Lucia.storage;
    Lucia.storage = MemoryStorage();
  });
  t.tearDown(() {
    Lucia.storage = previous;
    previous = null;
  });
}

/// Disposes, after each test in the enclosing file or group, every store
/// the test created and did not dispose, so tests need no `dispose()`
/// lines of their own.
///
/// ```dart
/// void main() {
///   disposeStoresAfterEachTest();
///   test('cart total', () {
///     final cart = ListCell<int>()..addAll([10, 30]);
///     expect(cart.fold(0, (a, b) => a + b), 40);
///   });
/// }
/// ```
///
/// What runs after each test:
/// - `StoreRef` and `StoreRef.family`: every app-wide instance made
///   during the test is disposed and forgotten (`reset`), so the next test
///   reads a fresh one, as `StoreRef.resetAll` would. Instances that
///   already existed when the test started (made in `setUpAll` or
///   `main`) are kept and stay shared.
/// - Every store (`Store`, `Cell`, `ListCell`, `AsyncCell`, ...) created
///   from the test's `setUp` to its end that is still undisposed is
///   disposed, newest first. Stores made before the test, and stores a
///   `Scope` or `pumpWithStores` already disposed, are left alone. The
///   library's app-lifetime stores (`LuciaScreen.size`,
///   `LuciaScreen.pixelRatio`, `Lucia.locale`) are never disposed, even
///   when a test is the first to use them. Nor are the stores that an
///   owner made before the test creates on first use during it: a
///   `TextCell`'s or `FormCells`' inner cells (`error`, `isValid`,
///   `isDirty`), and a store's lazy `own(...)` fields
///   (`late final results = own(AsyncCell...)`, `late final input =
///   textCell()`): their owner disposes them.
///
/// Every disposal runs even when one throws; the first error fails the
/// test. Stores are found through [Lucia.addObserver] (`onCreate`), so
/// while a test runs an observer is set: transitions are built for each
/// change, as with any observer. Call it once, before the tests, ahead of
/// other `setUp` calls so stores those make are covered too. [storeTest]
/// disposes its own store and needs none of this.
void disposeStoresAfterEachTest() {
  StoreTracker? tracker;
  t.setUp(() => tracker = StoreTracker.start());
  t.tearDown(() {
    final started = tracker;
    tracker = null;
    started?.stop();
  });
}

/// Tracks the stores and `StoreRef` instances created from [start] to
/// [stop], and disposes the ones still alive at [stop]. This is the body
/// of [disposeStoresAfterEachTest], for code that wants the same cleanup
/// around one block (a single test, a custom test runner).
///
/// ```dart
/// final tracker = StoreTracker.start();
/// final cart = ListCell<int>()..add(1);
/// tracker.stop(); // cart is disposed
/// ```
final class StoreTracker {
  StoreTracker._()
    : _refsBefore = storeRefInstances(),
      _ownerSerial = childStoreOwnerSerial() {
    Lucia.addObserver(_recorder);
  }

  /// Starts tracking: adds an observer through [Lucia.addObserver] and
  /// notes the `StoreRef` instances that already exist.
  factory StoreTracker.start() => StoreTracker._();

  final Set<Object> _refsBefore;
  final int _ownerSerial;
  final _StoreRecorder _recorder = _StoreRecorder();
  bool _stopped = false;

  /// The stores created since [start] that are not disposed yet, oldest
  /// first. The library's app-lifetime stores (`LuciaScreen.size`,
  /// `LuciaScreen.pixelRatio`, `Lucia.locale`) are left out: [stop] keeps
  /// them.
  List<Readable<Object?>> get liveStores => [
    for (final s in _recorder.live)
      if (!_keep(s)) s,
  ];

  /// Stops tracking and cleans up, as described on
  /// [disposeStoresAfterEachTest]: resets the `StoreRef` instances made
  /// since [start], then disposes the stores made since [start] that are
  /// still undisposed, newest first. Every disposal runs even when one
  /// throws; the first error is rethrown at the end. Calling it again
  /// does nothing.
  void stop() {
    if (_stopped) return;
    _stopped = true;
    Lucia.removeObserver(_recorder);
    Object? firstError;
    StackTrace? firstStack;
    void guarded(void Function() body) {
      try {
        body();
      } catch (error, stackTrace) {
        if (firstError == null) {
          firstError = error;
          firstStack = stackTrace;
        }
      }
    }

    guarded(() => resetStoreRefsExcept(_refsBefore));
    for (final store in _recorder.live.toList().reversed) {
      if (!store.isDisposed && !_keep(store)) guarded(store.dispose);
    }
    _recorder.live.clear();
    _recorder.created.clear();
    final error = firstError;
    if (error != null) Error.throwWithStackTrace(error, firstStack!);
  }

  /// Stores [stop] leaves alone although they were made since [start]:
  /// app-lifetime singletons, and stores that an owner made before
  /// [start] created lazily (a `TextCell`'s `error`/`isValid`, a
  /// `FormCells`' `isDirty`, a store's `late final x = own(...)` field or
  /// `textCell()`, also nested); that owner disposes them itself.
  bool _keep(Readable<Object?> store) =>
      _isAppLifetime(store) || _ownedFromBefore(store);

  bool _ownedFromBefore(Object store) {
    for (var child = store, depth = 0; depth < 64; depth++) {
      if (isChildOfOwnerBornBy(child, _ownerSerial)) return true;
      final owner = luciaOwnerOf(child) ?? childStoreOwner(child);
      if (owner == null) return false;
      // A store the recorder never saw was made before [start].
      if (owner is Readable<Object?> && !_recorder.created.contains(owner)) {
        return true;
      }
      child = owner;
    }
    return false;
  }
}

/// Library-owned singletons that live as long as the app (created lazily,
/// on first use, possibly inside a test): `LuciaScreen.size`,
/// `LuciaScreen.pixelRatio` and `Lucia.locale`. Disposing them would leave
/// their static references dead for every later test.
bool _isAppLifetime(Readable<Object?> store) =>
    isLuciaScreenStore(store) ||
    (store is Cell<String> && identical(store, Lucia.locale));

/// Keeps the stores created while it is added, minus those disposed.
class _StoreRecorder extends LuciaObserver {
  final LinkedHashSet<Readable<Object?>> live = LinkedHashSet.identity();

  /// Every store created while added, disposed ones too.
  final Set<Readable<Object?>> created = Set.identity();

  @override
  void onCreate(Readable<Object?> store) {
    live.add(store);
    created.add(store);
  }

  @override
  void onDispose(Readable<Object?> store) => live.remove(store);
}

/// Makes [store] show [states] one after another, for widget tests that
/// need a store in given states without running its real logic (FR-34).
/// The first state is applied at once; later ones [interval] apart. The
/// store's own methods, history and persistence are not involved.
///
/// ```dart
/// final store = QuoteStore();
/// await whenStates(store, [const AsyncLoading(), const AsyncData('hi')]);
/// ```
///
/// A store with `Persist` restores its saved state first, so saved data
/// cannot overwrite the given states later. When [Lucia.storage] is not
/// set, that restore reads a fresh [MemoryStorage] (nothing saved), and the
/// storage is unset again before this returns.
Future<void> whenStates<T>(
  Store<T> store,
  Iterable<T> states, {
  Duration interval = Duration.zero,
}) async {
  if (store is Persist<T>) {
    final installedStorage = Lucia.storage == null;
    if (installedStorage) Lucia.storage = MemoryStorage();
    try {
      store.peek; // runs the one-time restore
    } finally {
      if (installedStorage) Lucia.storage = null;
    }
  }
  var first = true;
  for (final state in states) {
    if (!first) await Future<void>.delayed(interval);
    first = false;
    debugReplaceState(store, state);
  }
}

class _ErrorRecorder extends LuciaObserver {
  _ErrorRecorder(this._next);
  final LuciaObserver? _next;
  final List<Object> errors = [];

  @override
  void onCreate(Readable<Object?> store) => _next?.onCreate(store);

  @override
  void onTransition(Transition<Object?> transition) =>
      _next?.onTransition(transition);

  @override
  void onDispose(Readable<Object?> store) => _next?.onDispose(store);

  @override
  void onAction(Readable<Object?>? store, String name, Object? data) =>
      _next?.onAction(store, name, data);

  @override
  void onError(
    Readable<Object?> store,
    String method,
    Object error,
    StackTrace stackTrace,
  ) {
    errors.add(error);
    _next?.onError(store, method, error, stackTrace);
  }
}

/// Analytics that records every call, for tests (FR-53).
///
/// ```dart
/// final analytics = RecordingAnalytics();
/// Lucia.analytics = analytics;
/// Lucia.analyticsEnabled = true;
/// cart.add(tea);
/// expect(analytics.events.single.$1, 'added_to_cart');
/// ```
final class RecordingAnalytics extends Analytics {
  /// Creates a recorder with no events yet.
  RecordingAnalytics();

  /// Every event: name and parameters.
  final List<(String, Map<String, Object?>)> events = [];

  /// Every screen view.
  final List<String> screens = [];

  /// Every user set (null on sign-out).
  final List<String?> users = [];

  /// How many times [reset] was called.
  int resets = 0;

  @override
  void event(String name, [Map<String, Object?> params = const {}]) =>
      events.add((name, params));

  @override
  void screen(String name) => screens.add(name);

  @override
  void user(String? id, [Map<String, Object?> properties = const {}]) =>
      users.add(id);

  @override
  void reset() => resets++;
}

/// One error recorded by [RecordingCrashes].
typedef RecordedError = ({
  Object error,
  bool fatal,
  String? reason,
  Map<String, Object?> context,
});

/// Crash reporting that records every call, for tests (FR-53).
///
/// ```dart
/// final crashes = RecordingCrashes();
/// Lucia.crashes = crashes;
/// expect(crashes.errors.single.context['store'], 'CartStore');
/// ```
final class RecordingCrashes extends CrashReporter {
  /// Creates a recorder with no errors yet.
  RecordingCrashes();

  /// Every error recorded.
  final List<RecordedError> errors = [];

  /// Every breadcrumb, as it happened ([liveBreadcrumbs] is on). The
  /// same lines are in `Lucia.breadcrumbs`.
  final List<String> breadcrumbs = [];

  @override
  bool get liveBreadcrumbs => true;

  /// Every user set.
  final List<String?> users = [];

  @override
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) => errors.add((
    error: error,
    fatal: fatal,
    reason: reason,
    context: context,
  ));

  @override
  void breadcrumb(String line) => breadcrumbs.add(line);

  @override
  void user(String? id) => users.add(id);
}

/// Seeds or fakes the stores a screen creates itself (`Scope.override`),
/// and drives the screen with one-line steps (type, tap, check text).
extension LuciaWidgetTester on WidgetTester {
  /// Types [text] into the first text field, waits [settle] (for a debounce
  /// or a fake API's delay), then rebuilds once. One call for the
  /// `enterText` + `pump(settle)` + `pump()` that search boxes need.
  ///
  /// ```dart
  /// await tester.typeText('tea', const Duration(milliseconds: 400));
  /// ```
  Future<void> typeText(String text, [Duration settle = Duration.zero]) async {
    await enterText(find.byType(EditableText).first, text);
    await pump(settle);
    await pump();
  }

  /// Taps the widget showing [text] and rebuilds once.
  ///
  /// ```dart
  /// await tester.tapText('Add tea');
  /// ```
  Future<void> tapText(String text) async {
    await tap(find.text(text));
    await pump();
  }

  /// Checks that exactly one widget shows [text].
  void expectText(String text) => t.expect(find.text(text), findsOneWidget);

  /// Checks that exactly one widget shows each of [texts].
  ///
  /// ```dart
  /// tester.expectTexts(['Cart: 2', 'Total: 110']);
  /// ```
  void expectTexts(Iterable<String> texts) => texts.forEach(expectText);

  /// Pumps [widget] under `Scope.override(stores: stores, refs: refs)`:
  /// any `Scope` inside [widget] that would create a store of a type in
  /// [stores] (or a `StoreRef` in [refs]) uses the given one instead, from
  /// the first frame.
  ///
  /// ```dart
  /// await tester.pumpWithStores(const ShopPage(), stores: [Cart()..add(tea)]);
  /// ```
  ///
  /// The given stores (and ref values) that are `Disposable` are disposed
  /// when the test ends; pass `dispose: false` to keep them.
  Future<void> pumpWithStores(
    Widget widget, {
    List<Object> stores = const [],
    List<RefOverride> refs = const [],
    bool dispose = true,
    Duration? duration,
  }) {
    if (dispose) {
      addTearDown(() {
        for (final s in [...stores, for (final r in refs) r.value]) {
          if (s is Disposable) s.dispose();
        }
      });
    }
    return pumpWidget(
      // lucia_test is used from tests only.
      // ignore: invalid_use_of_visible_for_testing_member
      Scope.override(stores: stores, refs: refs, child: widget),
      duration: duration,
    );
  }
}

/// A clock a [timeTest] body moves by hand: no real waiting.
final class FakeTime {
  FakeTime._(this._tester);
  final WidgetTester _tester;

  /// Moves time forward by [milliseconds]: timers (debounce, delays) that
  /// come due run, in order, then pending microtasks.
  Future<void> ms(int milliseconds) =>
      _tester.pump(Duration(milliseconds: milliseconds));

  /// Moves time forward by [seconds].
  Future<void> seconds(int seconds) => ms(seconds * 1000);

  /// For each of [values]: runs [action] with it, then moves time forward
  /// by [gapMs]. The shape of "the user types a, ap, app, 50 ms apart".
  ///
  /// ```dart
  /// await time.each(['a', 'ap', 'app'], 50, (q) => search(q));
  /// ```
  Future<void> each<V>(
    Iterable<V> values,
    int gapMs,
    void Function(V value) action,
  ) async {
    for (final v in values) {
      action(v);
      await ms(gapMs);
    }
  }
}

/// Defines a test whose clock is fake: `Timer`s, `Future.delayed` and
/// `loadDebounced` run when [FakeTime] moves, never in real time, so a
/// one-second debounce test takes no second.
///
/// ```dart
/// timeTest('debounce makes one request', (time) async {
///   final results = AsyncCell<int>.data(0);
///   results.loadDebounced(const Duration(milliseconds: 300), fetch);
///   await time.ms(300);
///   expect(results, isAsyncData(1));
/// });
/// ```
void timeTest(String description, Future<void> Function(FakeTime time) body) =>
    t.testWidgets(description, (tester) => body(FakeTime._(tester)));

/// Matches an [AsyncLoading] state, or a store (`AsyncCell`, `Store`) whose
/// current state is one.
///
/// ```dart
/// expect(results, isAsyncLoading);
/// ```
final Matcher isAsyncLoading = const _AsyncMatcher<AsyncLoading<Object?>>(
  'AsyncLoading',
  null,
);

/// Matches an [AsyncData] state, or a store whose state is one. With
/// [value] (a value or a matcher) the data must match it too.
///
/// ```dart
/// expect(results, isAsyncData(hasLength(2)));
/// expect(results.state, isAsyncData());
/// ```
Matcher isAsyncData([Object? value = _none]) =>
    _AsyncMatcher<AsyncData<Object?>>(
      'AsyncData',
      identical(value, _none) ? null : (s) => (s as AsyncData<Object?>).value,
      value,
    );

/// Matches an [AsyncError] state, or a store whose state is one. With
/// [error] (a value or a matcher) the error must match it too.
///
/// ```dart
/// expect(results, isAsyncError());
/// expect(results, isAsyncError(isA<StateError>()));
/// ```
Matcher isAsyncError([Object? error = _none]) =>
    _AsyncMatcher<AsyncError<Object?>>(
      'AsyncError',
      identical(error, _none) ? null : (s) => (s as AsyncError<Object?>).error,
      error,
    );

/// Marks an argument that was left out, so an explicit `null` can be matched.
const Object _none = _None();

final class _None {
  const _None();
}

class _AsyncMatcher<S> extends Matcher {
  const _AsyncMatcher(this._name, this._pick, [this._inner]);
  final String _name;
  final Object? Function(Object?)? _pick;
  final Object? _inner;

  Object? _stateOf(Object? item) =>
      item is Readable<Object?> ? item.peek : item;

  @override
  bool matches(Object? item, Map<Object?, Object?> matchState) {
    final state = _stateOf(item);
    if (state is! S) return false;
    final pick = _pick;
    return pick == null || wrapMatcher(_inner).matches(pick(state), matchState);
  }

  @override
  Description describe(Description description) {
    description.add(_name);
    if (_pick != null) {
      description.add(' with ').addDescriptionOf(wrapMatcher(_inner));
    }
    return description;
  }

  @override
  Description describeMismatch(
    Object? item,
    Description mismatchDescription,
    Map<Object?, Object?> matchState,
    bool verbose,
  ) => mismatchDescription.add('is ${_stateOf(item)}');
}
