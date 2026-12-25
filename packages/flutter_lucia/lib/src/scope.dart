import 'dart:core';
import 'dart:core' as core show override;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:lucia/src/core.dart';

import 'debug_checks.dart';
import 'owned.dart';
import 'watch.dart';

const Object _noKey = _NoKey();

class _NoKey {
  const _NoKey();
}

/// One registration in a [Scope]: an existing value, a no-argument factory
/// (one shared instance) or a one-argument factory (one instance per key).
final class _Entry {
  _Entry.value(Object this.instance) : factory = null, tag = null;
  _Entry.factory(Function this.factory) : tag = storeRefTag(factory);

  final Function? factory;
  Object? instance;
  Family<Object?, Object>? family;

  /// Whether this entry's factory is running (circular-dependency check).
  bool building = false;

  /// The tag of a tagged `StoreRef`'s factory: found only through that
  /// reference, never by type alone.
  final Object? tag;

  bool provides<T>() =>
      tag == null &&
      (factory == null ? instance is T : factory is T Function());

  bool providesTagged<T>(Object tag) =>
      this.tag == tag && factory is T Function();

  bool providesFamily<T>() => factory is T Function(Never);
}

/// Creates stores lazily for its subtree and disposes them when it leaves
/// the tree (FR-08).
///
/// ```dart
/// Scope(
///   create: [
///     AuthStore.new,                      // tear-offs work (FR-17)
///     () => CartStore(Scope.read()),      // dependency from this or a parent scope (FR-13)
///     ProductStore.new,                   // one parameter = one store per key (FR-22)
///   ],
///   child: const ShopPage(),
/// )
/// // context.of<AuthStore>(), context.of<ProductStore>('p1')
/// ```
///
/// Entries are looked up by their return type. The list is read once;
/// later rebuilds with a different list do not replace existing stores.
class Scope extends StatefulWidget {
  /// Creates a scope that owns and disposes what it creates.
  ///
  /// With [link], widgets outside this subtree can read these stores through
  /// [Scope.linked] while this scope is alive.
  const Scope({
    super.key,
    required List<Function> create,
    required this.child,
    ScopeLink? link,
    this.lazy = true,
  }) : _create = create,
       _values = const [],
       _link = link,
       _overriding = null;

  /// Provides existing objects without owning them: they are not disposed
  /// when this scope goes away (FR-21). Use it to hand a store to a pushed
  /// route or dialog, or to inject a prepared store in a widget test.
  const Scope.value({
    super.key,
    required List<Object> values,
    required this.child,
  }) : _create = const [],
       _values = values,
       _link = null,
       lazy = true,
       _overriding = null;

  Scope._override({
    super.key,
    required List<Object> stores,
    required List<RefOverride> refs,
    required this.child,
  }) : _create = const [],
       _values = stores,
       _link = null,
       lazy = true,
       _overriding = _Overrides(refs);

  final List<Function> _create;

  /// Whether stores are created when first read (the default). With
  /// `lazy: false` every no-argument factory in `create` runs when this
  /// scope is mounted, in list order: use it for a store that must start
  /// working at app start (an auth listener, a socket) without anyone
  /// reading it. Factories that take a key (families) stay lazy, and so
  /// does everything under `Scope.override` (tests replace stores, so the
  /// real ones are only built when read).
  final bool lazy;
  final List<Object> _values;
  final ScopeLink? _link;

  /// Non-null only for [Scope.override].
  final _Overrides? _overriding;

  List<RefOverride>? get _refOverrides => _overriding?.refs;

  /// For tests: replaces stores that scopes below would create, without
  /// changing the screen under test.
  ///
  /// ```dart
  /// await tester.pumpWidget(Scope.override(
  ///   stores: [Cart()..add(tea)],          // used instead of Cart.new below
  ///   refs: [productRef('p1').overrideWith(fakeP1)],
  ///   child: const ShopPage(),             // has its own Scope(create: [Cart.new])
  /// ));
  /// ```
  ///
  /// - [stores]: when a `Scope` below is about to create a store for the
  ///   type being read, it takes the store of that type from this list
  ///   instead and never calls its own factory. The stores are also
  ///   provided directly, like `Scope.value`, so `context.of<T>()` and
  ///   `StoreRef<T>.of(context)` return them where no scope below creates
  ///   one.
  /// - [refs]: `ref.overrideWith(value)` for a `StoreRef` or one family
  ///   member (`ref(key).overrideWith(value)`): used for `ref.of(context)`,
  ///   `ref.read()` inside factories, and wherever a scope below registers
  ///   `ref.create`.
  ///
  /// The test owns these stores: no scope disposes them. The nearest
  /// override wins. Overrides only reach what is looked up through the
  /// widget tree (not `StoreRef.instance` or `read()` outside a factory).
  ///
  /// Test-only: the analyzer flags uses outside tests, it throws when the
  /// app is not running under a test binding, and in release builds it is
  /// compiled away to [child].
  @visibleForTesting
  static Widget override({
    Key? key,
    List<Object> stores = const [],
    List<RefOverride> refs = const [],
    required Widget child,
  }) {
    if (kReleaseMode) return child;
    return Scope._override(key: key, stores: stores, refs: refs, child: child);
  }

  /// Lets [child] read the stores of the scope created with [link], and
  /// that scope's ancestors, though [child] is not inside it: for example
  /// a screen pushed above the screen that owns the stores. The stores stay
  /// owned (and disposed) by that scope.
  static Widget linked({
    Key? key,
    required ScopeLink link,
    required Widget child,
  }) => _ScopeMarker.linked(key: key, link: link, child: child);

  /// The subtree that can read these stores.
  final Widget child;

  /// One widget for one screen's object (FR-44): creates it with [create]
  /// for this widget's lifetime (disposing it after, when `Disposable`),
  /// provides it to children like `Scope`, and rebuilds [builder] when
  /// what it reads changes, like `Watch`.
  ///
  /// ```dart
  /// Scope.watch(Counter.new, (c) => Text('Clicks: ${c.count}'))
  /// ```
  static Widget watch<T extends Object>(
    T Function() create,
    Widget Function(T value) builder, {
    Key? key,
  }) => Scope(
    key: key,
    create: [create],
    child: scopeWatch((context) => builder(context.of<T>())),
  );

  /// Reads [T] from the scope that is creating a store right now, or its
  /// ancestors. Only valid inside a `create` factory (or a constructor it
  /// calls); in widgets use `context.of<T>()`.
  static T read<T extends Object>([Object? key = _noKey]) {
    final creating = _ScopeState._creating;
    if (creating == null) {
      // The how-to-fix text is debug-only: release builds carry one line.
      var message =
          'Lucia: Scope.read<$T>() was called outside a Scope factory.';
      assert(() {
        message +=
            '\nUse it inside Scope(create: [() => MyStore(Scope.read())]); '
            'in widgets use context.of<$T>().';
        return true;
      }());
      throw FlutterError(message);
    }
    return creating.of<T>(key);
  }

  // `override` here names Scope.override, so the annotation is prefixed.
  @core.override
  State<Scope> createState() => _ScopeState();
}

class _ScopeState extends State<Scope> {
  static _ScopeState? _creating;

  /// Mounted `Scope.override` widgets. While 0 (always, outside tests),
  /// creating a store costs one int comparison more than before.
  static int _overrides = 0;

  @override
  void initState() {
    super.initState();
    assert(debugInstallLuciaChecks());
    widget._overriding?._mounted();
    widget._link?._state = this;
    setStoreRefScopedLookup(_refLookup);
    if (!widget.lazy && _overrides == 0) {
      try {
        _createEagerly();
      } catch (_) {
        // A State whose initState threw is never disposed: clean up here.
        try {
          _disposeCreated();
        } catch (_) {}
        final link = widget._link;
        if (link != null && identical(link._state, this)) link._state = null;
        widget._overriding?._unmounted();
        rethrow;
      }
    }
  }

  /// `StoreRef.read()` inside a factory: the scope being created first.
  static Object? _refLookup(StoreRef<Object> ref) {
    final creating = _creating;
    if (creating == null) return null;
    return creating._findRef(ref);
  }

  /// What [ref] names in this scope or an ancestor, or null (FR-70, FR-74).
  Object? _findRef(StoreRef<Object> ref) {
    if (_overrides != 0) return _findRefOverridden(ref);
    final tag = ref.tag;
    if (tag != null) {
      return ref.withType(<X extends Object>() => _findTagged<X>(tag));
    }
    final (keyed, key) = storeRefKey(ref);
    return ref.withType(<X extends Object>() => _find<X>(keyed ? key : _noKey));
  }

  /// The nearest store of a tagged `StoreRef` ([tag]) from this scope or
  /// an ancestor, or null.
  T? _findTagged<T extends Object>(Object tag) {
    for (_ScopeState? scope = this; scope != null; scope = scope._parent) {
      final found = scope._tagged<T>(tag);
      if (found != null) return found;
    }
    return null;
  }

  /// [_findRef] while a `Scope.override` is mounted (tests only).
  @pragma('vm:never-inline')
  Object? _findRefOverridden(StoreRef<Object> ref) {
    final (keyed, key) = storeRefKey(ref);
    return ref.withType(<X extends Object>() {
      for (_ScopeState? scope = this; scope != null; scope = scope._parent) {
        final overrides = scope.widget._refOverrides;
        if (overrides != null) {
          for (final o in overrides) {
            if (o.ref == ref) return o.value;
          }
        }
        final tag = ref.tag;
        final found = tag != null
            ? scope._tagged<X>(tag)
            : keyed
            ? scope._member<X>(key)
            : scope._single<X>();
        if (found != null) return found;
      }
      return null;
    });
  }

  /// Throws unless a test binding runs the app: `Scope.override` must not
  /// reach a real app run.
  static void _checkTestBinding() {
    final binding = WidgetsBinding.instance.runtimeType.toString();
    if (!binding.contains('TestWidgetsFlutterBinding')) {
      throw FlutterError(
        'Lucia: Scope.override is for tests only, but this app runs with '
        '$binding.\nRemove the Scope.override from app code.',
      );
    }
  }

  /// Puts the override for [entry] in place, if there is one. The test owns
  /// it: it never goes into `_createdOrder`, so this scope never disposes it.
  @pragma('vm:never-inline')
  bool _useOverride<T extends Object>(_Entry entry) {
    final override = _overrideFor<T>(entry);
    if (override == null) return false;
    entry.instance = override;
    return true;
  }

  /// The override for the store this scope is about to create with [entry]
  /// when [T] is read, from the nearest `Scope.override` above, or null.
  T? _overrideFor<T extends Object>(_Entry entry) {
    for (_ScopeState? scope = this; scope != null; scope = scope._parent) {
      final refs = scope.widget._refOverrides;
      if (refs == null) continue;
      for (final o in refs) {
        if (!storeRefKey(o.ref).$1 && identical(o.ref.create, entry.factory)) {
          return o.value as T;
        }
      }
      final matches = scope.widget._values.whereType<T>().toList();
      if (matches.length == 1) return matches.single;
      if (matches.length > 1) {
        final exact = matches.where((m) => m.runtimeType == T).toList();
        if (exact.length == 1) return exact.single;
        throw FlutterError(
          'Lucia: Scope.override has ${matches.length} stores that are $T; '
          'keep one, or override a StoreRef with ref.overrideWith(value).',
        );
      }
    }
    return null;
  }

  /// The override for family member [key] that this scope's family [entry]
  /// would create, from the nearest `Scope.override` above, or null.
  T? _memberOverrideFor<T extends Object>(_Entry entry, Object? key) {
    for (_ScopeState? scope = this; scope != null; scope = scope._parent) {
      final refs = scope.widget._refOverrides;
      if (refs == null) continue;
      RefOverride? byType;
      for (final o in refs) {
        final (keyed, k) = storeRefKey(o.ref);
        if (!keyed || k != key || o.value is! T) continue;
        if (identical(storeRefFamilyCreate(o.ref), entry.factory)) {
          return o.value as T;
        }
        byType ??= o;
      }
      if (byType != null) return byType.value as T;
    }
    return null;
  }

  /// The nearest [T] (or family member for [key]) from this scope or an
  /// ancestor, or null.
  // `key is _NoKey`, not `identical(key, _noKey)`: the compilers see the
  // type test is always true when no call passes a key, and drop families
  // (and Family) from apps that do not use them.
  T? _find<T extends Object>([Object? key = _noKey]) {
    for (_ScopeState? scope = this; scope != null; scope = scope._parent) {
      final found = key is _NoKey ? scope._single<T>() : scope._member<T>(key);
      if (found != null) return found;
    }
    return null;
  }

  late final List<_Entry> _entries = [
    for (final value in widget._values) _Entry.value(value),
    for (final factory in widget._create) _checked(factory),
  ];
  final List<_Entry> _createdOrder = [];
  final Map<Type, _Entry?> _byType = {};
  // Late: only families use it, so a scope without them never builds it.
  late final Map<Type, _Entry?> _familyByType = {};

  static _Entry _checked(Function factory) {
    if (factory is Object Function() || factory is Object Function(Never)) {
      return _Entry.factory(factory);
    }
    var message = 'Lucia: bad Scope.create entry.';
    assert(() {
      message =
          'Lucia: Scope.create entries take no parameters (AuthStore.new, '
          '() => CartStore(Scope.read())) or one key (ProductStore.new). '
          'Got ${factory.runtimeType}.';
      return true;
    }());
    throw FlutterError(message);
  }

  /// The enclosing scope. This state's element sits above its own marker,
  /// so the lookup finds the parent's marker.
  _ScopeState? get _parent {
    final marker = context
        .getElementForInheritedWidgetOfExactType<_ScopeMarker>();
    // A dead Scope.linked counts as no scope (as in StoreRef.of): the
    // walk ends there instead of throwing.
    return (marker?.widget as _ScopeMarker?)?.liveState;
  }

  R _asCreator<R>(R Function() body) {
    final previous = _creating;
    _creating = this;
    try {
      return body();
    } finally {
      _creating = previous;
    }
  }

  T? _single<T extends Object>() {
    // Hit path (every `context.of` after the first): one map lookup, no
    // closure allocated.
    final entry = _byType[T] ?? _resolve<T>();
    if (entry == null) return null;
    final existing = entry.instance;
    if (existing != null) return existing as T;
    if (_overrides != 0 && _useOverride<T>(entry)) return entry.instance as T;
    return _create<T>(entry);
  }

  /// Keyed by (tag, type): refs of different types may share a tag. Late:
  /// only tagged refs use it, so a scope without them never builds it.
  late final Map<Object, _Entry?> _byTag = {};

  /// The store of this scope's entry for a tagged `StoreRef`, created on
  /// first use, or null when this scope has none.
  T? _tagged<T extends Object>(Object tag) {
    final entry = _byTag.putIfAbsent((
      tag,
      T,
    ), () => _entries.where((e) => e.providesTagged<T>(tag)).firstOrNull);
    if (entry == null) return null;
    final existing = entry.instance;
    if (existing != null) return existing as T;
    if (_overrides != 0 && _useOverride<T>(entry)) return entry.instance as T;
    return _create<T>(entry);
  }

  /// Creates the store of [entry] (a no-argument factory) for [T].
  T _create<T extends Object>(_Entry entry) {
    if (entry.building) {
      throw FlutterError('Lucia: circular dependency while creating $T.');
    }
    entry.building = true;
    final previous = _creating;
    _creating = this;
    final T created;
    try {
      created = (entry.factory! as T Function())();
    } finally {
      _creating = previous;
      entry.building = false;
    }
    entry.instance = created;
    _createdOrder.add(entry);
    _readyAfterFrame(created);
    return created;
  }

  /// `lazy: false`: creates every no-argument factory now, in list order.
  void _createEagerly() {
    for (final entry in _entries) {
      final factory = entry.factory;
      if (factory is! Object Function() || entry.instance != null) continue;
      if (entry.building) continue; // created by an earlier one
      entry.building = true;
      try {
        final created = _asCreator(factory);
        entry.instance = created;
        _createdOrder.add(entry);
        _readyAfterFrame(created);
      } finally {
        entry.building = false;
      }
    }
  }

  /// The entry providing [T], found once and cached (also when absent).
  _Entry? _resolve<T extends Object>() {
    if (_byType.containsKey(T)) return null;
    _Entry? found;
    for (final e in _entries) {
      if (e.provides<T>()) {
        found = e;
        break;
      }
    }
    return _byType[T] = found;
  }

  T? _member<T extends Object>(Object? key) {
    final entry = _familyByType.putIfAbsent(
      T,
      () => _entries.where((e) => e.providesFamily<T>()).firstOrNull,
    );
    if (entry == null) return null;
    if (_overrides != 0) {
      final override = _memberOverrideFor<T>(entry, key);
      if (override != null) return override;
    }
    final family = entry.family ??= () {
      _createdOrder.add(entry);
      return Family<Object?, Object>(
        (k) => _readyAfterFrame(
          _asCreator(() => Function.apply(entry.factory!, [k]) as Object),
        ),
      );
    }();
    return family[key] as T;
  }

  /// Calls `onReady` on a store this scope created, after the frame that
  /// shows it (FR-42).
  Object _readyAfterFrame(Object created) {
    if (isLuciaStore(created)) {
      final binding = WidgetsBinding.instance;
      binding.addPostFrameCallback((_) => markStoreReady(created));
      binding.ensureVisualUpdate();
    }
    return created;
  }

  /// [caller] is the widget that asked, for the error message only.
  T of<T extends Object>(Object? key, [BuildContext? caller]) {
    for (_ScopeState? scope = this; scope != null; scope = scope._parent) {
      final found = key is _NoKey ? scope._single<T>() : scope._member<T>(key);
      if (found != null) return found;
    }
    throw _missing<T>(this, key, caller);
  }

  void evict<T extends Object>(Object? key) {
    for (_ScopeState? scope = this; scope != null; scope = scope._parent) {
      final entry = scope._entries
          .where((e) => e.providesFamily<T>())
          .firstOrNull;
      if (entry != null) {
        entry.family?.evict(key);
        return;
      }
    }
  }

  @override
  void didUpdateWidget(Scope oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldLink = oldWidget._link;
    final newLink = widget._link;
    if (!identical(oldLink, newLink)) {
      if (oldLink != null && identical(oldLink._state, this)) {
        oldLink._state = null;
      }
      newLink?._state = this;
    }
    final oldOverriding = oldWidget._overriding;
    final newOverriding = widget._overriding;
    if ((oldOverriding == null) != (newOverriding == null)) {
      oldOverriding?._unmounted();
      newOverriding?._mounted();
    }
  }

  @override
  void dispose() {
    final link = widget._link;
    if (link != null && identical(link._state, this)) link._state = null;
    widget._overriding?._unmounted();
    try {
      _disposeCreated();
    } finally {
      super.dispose();
    }
  }

  /// Disposes what this scope created, newest first. One that throws does
  /// not stop the rest; the first error is rethrown after all of them.
  void _disposeCreated() {
    Object? error;
    StackTrace? stack;
    // Only factory entries are ever in _createdOrder: Scope.value
    // instances are never disposed here (FR-21).
    final created = _createdOrder;
    for (var i = created.length - 1; i >= 0; i--) {
      final entry = created[i];
      try {
        final instance = entry.instance;
        // The family through `?? instance` and Disposable, never as a
        // Family call: an app without families then keeps no Family code.
        final Object? family = entry.family ?? instance;
        if (!identical(family, instance) && family is Disposable) {
          family.dispose();
        }
        final factory = entry.factory;
        final disposer = factory == null ? null : ownedDisposerFor(factory);
        if (instance != null && disposer != null) {
          disposer(instance);
        } else if (instance is Disposable) {
          instance.dispose();
        }
      } catch (e, s) {
        error ??= e;
        stack ??= s;
      }
    }
    if (error != null) Error.throwWithStackTrace(error, stack!);
  }

  @override
  void reassemble() {
    super.reassemble();
    reassembleLucia();
  }

  @override
  Widget build(BuildContext context) =>
      _ScopeMarker(state: this, child: widget.child);
}

/// What makes a [Scope] a `Scope.override`: made only there, and release
/// builds compile `Scope.override` away. Counting mounted overrides is a
/// method of this class, so it is not in an app at all: dart2js (whose
/// type inference also reads code behind tests it later folds) then sees
/// [_ScopeState._overrides] stay 0 and drops the override lookups.
final class _Overrides {
  _Overrides(this.refs);

  final List<RefOverride> refs;

  void _mounted() {
    _ScopeState._checkTestBinding();
    _ScopeState._overrides++;
  }

  void _unmounted() => _ScopeState._overrides--;
}

/// One `StoreRef` replaced in a test: made by `ref.overrideWith(value)`,
/// passed to `Scope.override(refs: [...])`.
final class RefOverride {
  const RefOverride._(this.ref, this.value);

  /// The reference (or family member) being replaced.
  final StoreRef<Object> ref;

  /// What [ref] gives instead, owned by the test.
  final Object value;
}

/// Connects a [Scope] to widgets outside its subtree ([Scope.linked]).
final class ScopeLink {
  _ScopeState? _state;

  /// Whether the linked scope is alive.
  bool get isAttached => _state != null;
}

class _ScopeMarker extends InheritedWidget {
  const _ScopeMarker({required _ScopeState state, required super.child})
    : _state = state,
      _link = null;

  const _ScopeMarker.linked({
    super.key,
    required ScopeLink link,
    required super.child,
  }) : _state = null,
       _link = link;

  final _ScopeState? _state;
  final ScopeLink? _link;

  /// The scope, or null for a [Scope.linked] whose Scope is gone (or not
  /// built yet): treated as no scope at all.
  _ScopeState? get liveState => _state ?? _link?._state;

  _ScopeState get state {
    final state = liveState;
    if (state == null) {
      throw FlutterError(
        'Lucia: the Scope this widget is linked to is not alive (yet).',
      );
    }
    return state;
  }

  @override
  bool updateShouldNotify(_ScopeMarker oldWidget) => false;
}

FlutterError _missing<T>(
  _ScopeState? from,
  Object? key, [
  BuildContext? caller,
]) {
  // The explanations (and the tree walks behind them) are debug-only:
  // release builds carry one short message.
  FlutterError? explained;
  assert(() {
    explained = _debugMissing<T>(from, key, caller);
    return true;
  }());
  return explained ??
      FlutterError('Lucia: no Scope above this widget provides $T.');
}

/// Debug builds only: the message for [_missing], with the likely cause.
FlutterError _debugMissing<T>(
  _ScopeState? from,
  Object? key,
  BuildContext? caller,
) {
  final keyed = !identical(key, _noKey);
  var hasOther = false;
  for (var scope = from; scope != null; scope = scope._parent) {
    if (scope._entries.any(
      (e) => keyed ? e.provides<T>() : e.providesFamily<T>(),
    )) {
      hasOther = true;
    }
  }
  if (hasOther && !keyed) {
    return FlutterError(
      'Lucia: $T is registered with one parameter, so it is a family: read it '
      'with context.of<$T>(key).\nIf that parameter is a dependency, register '
      '() => $T(Scope.read()) instead.',
    );
  }
  if (hasOther && keyed) {
    return FlutterError(
      'Lucia: $T is registered without a key parameter; read it with '
      'context.of<$T>().',
    );
  }
  if (caller != null && _debugScopeBelow<T>(caller, keyed)) {
    return FlutterError(
      'Lucia: no Scope above this widget provides $T.\n'
      'A Scope that provides $T is below this widget, not above it: most '
      "likely the Scope is built in this same widget's build method. That "
      'build, and callbacks written in it such as onPressed, use this '
      "widget's context, which is beside the Scope, not below it.\n"
      'Move the code that reads $T into a child widget or a Builder, or use '
      'Scope.watch($T.new, (value) => ...).',
    );
  }
  return FlutterError(
    'Lucia: no Scope above this widget provides $T.\n'
    'Add Scope(create: [$T.new], child: ...) above it.',
  );
}

/// Debug builds only: whether a mounted Scope below [caller] provides
/// [T], which means the Scope was put under the widget that reads it
/// (usually built in that widget's own build method). Walks at most a few
/// thousand elements, and only on the way to an error.
bool _debugScopeBelow<T>(BuildContext caller, bool keyed) {
  if (caller is! Element) return false;
  var budget = 5000;
  var found = false;
  void visit(Element element) {
    if (found || budget-- <= 0) return;
    if (element is StatefulElement) {
      final state = element.state;
      if (state is _ScopeState &&
          state._entries.any(
            (e) => keyed ? e.providesFamily<T>() : e.provides<T>(),
          )) {
        found = true;
        return;
      }
    }
    // visitChildren, unlike visitChildElements, may run during a build.
    element.visitChildren(visit);
  }

  caller.visitChildren(visit);
  return found;
}

/// Reads a [StoreRef] from widgets (FR-70).
extension StoreRefOf<T extends Object> on StoreRef<T> {
  /// The [T] provided by the nearest enclosing `Scope` (for a family
  /// member, the Scope's family member for the same key), or the app-wide
  /// instance when none provides it. Never throws "not found". Does not
  /// subscribe: reading `.state` inside a `Watch` does.
  T of(BuildContext context) {
    assert(debugInstallLuciaChecks());
    final marker = context
        .getElementForInheritedWidgetOfExactType<_ScopeMarker>();
    // A dead link counts as no scope: fall back to the app-wide instance.
    final scoped = (marker?.widget as _ScopeMarker?)?.liveState?._findRef(this);
    return scoped as T? ?? instance;
  }

  /// For tests: makes `Scope.override(refs: [...])` give [value] for this
  /// reference (or family member). Type-safe: [value] must be a [T].
  @visibleForTesting
  RefOverride overrideWith(T value) => RefOverride._(this, value);
}

/// Store lookup from widgets.
extension LuciaContext on BuildContext {
  /// The nearest [T] provided by an enclosing [Scope]. Pass [key] for a
  /// store registered with a one-parameter factory (FR-22). Does not
  /// subscribe: reading `.state` inside a `Watch` does.
  T of<T extends Object>([Object? key = _noKey]) {
    assert(debugInstallLuciaChecks());
    final marker = getElementForInheritedWidgetOfExactType<_ScopeMarker>();
    if (marker == null) throw _missing<T>(null, key, this);
    return (marker.widget as _ScopeMarker).state.of<T>(key, this);
  }

  /// Disposes and forgets the [T] created for [key] (FR-22).
  void evict<T extends Object>(Object? key) {
    final marker = getElementForInheritedWidgetOfExactType<_ScopeMarker>();
    (marker?.widget as _ScopeMarker?)?.liveState?.evict<T>(key);
  }
}
