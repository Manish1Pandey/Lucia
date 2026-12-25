part of '../core.dart';

/// A store declared once that can never be missing (FR-70).
///
/// ```dart
/// final cart = StoreRef(CartStore.new);
///
/// cart.of(context)                    // nearest Scope's, else the app-wide one
/// Scope(create: [cart.create], ...)   // one CartStore for this subtree
/// Scope(create: [FakeCart.new], ...)  // replaced in a widget test
/// ```
///
/// Reading it never fails: without a `Scope` that provides [T], the
/// app-wide instance is created on first use and kept until [reset], or,
/// with [autoDispose], until nothing listens to it any more (FR-74).
///
/// One store per key: [StoreRef.family].
final class StoreRef<T extends Object> {
  /// A reference to the store made by [create].
  ///
  /// With [autoDispose], the app-wide instance is disposed and forgotten
  /// once nothing listens to it (checked after a microtask, so a widget
  /// moving in the tree keeps it); the next read creates a fresh one.
  ///
  /// With [keepFor], it is kept that long after the last listener left
  /// (implies [autoDispose]): going back to a screen within that time
  /// finds the same store instead of a fresh one.
  ///
  /// With [tag], this reference is a second (third, ...) store of the same
  /// type that lives side by side with the others, also in one `Scope`
  /// (GetX `tag:`):
  ///
  /// ```dart
  /// final cart = StoreRef(CartStore.new);
  /// final wishlist = StoreRef(CartStore.new, tag: 'wishlist');
  /// Scope(create: [cart.create, wishlist.create], child: ...);
  /// wishlist.of(context); // the wishlist's CartStore, not the cart's
  /// ```
  StoreRef(
    T Function() create, {
    bool autoDispose = false,
    this.keepFor,
    this.tag,
  }) : create = tag == null ? create : _taggedFactory(create, tag),
       autoDispose = autoDispose || keepFor != null,
       _family = null,
       _key = null;

  StoreRef._member(this.create, StoreFamilyRef<Object?, T> family, Object? key)
    : _family = family,
      _key = key,
      autoDispose = family.autoDispose,
      keepFor = family.keepFor,
      tag = null;

  /// One store per key (FR-74):
  ///
  /// ```dart
  /// final product = StoreRef.family((String id) => ProductStore(id));
  /// product('p1').of(context);
  /// ```
  static StoreFamilyRef<K, T> family<K, T extends Object>(
    T Function(K key) create, {
    bool autoDispose = false,
    Duration? keepFor,
  }) => StoreFamilyRef<K, T>._(create, autoDispose || keepFor != null, keepFor);

  /// Makes a new [T]. Pass it to `Scope(create: [...])` for a store owned by
  /// that scope.
  final T Function() create;

  /// Whether the app-wide instance is disposed once nothing listens to it.
  final bool autoDispose;

  /// Tells this reference apart from others of the same type, or null.
  /// A `Scope` finds a tagged reference's store only through the
  /// reference (`ref.of(context)`, `ref.read()`), never by type alone.
  final Object? tag;

  /// How long the app-wide instance is kept after the last listener left,
  /// before it is disposed; null disposes it right away (with
  /// [autoDispose]).
  final Duration? keepFor;

  final StoreFamilyRef<Object?, T>? _family;
  final Object? _key;
  T? _instance;

  static final Set<StoreRef<Object>> _live = {};

  /// Finds [T] in the `Scope` being created right now, if any. Set by
  /// `flutter_lucia`.
  static Object? Function(StoreRef<Object> ref)? _scopedLookup;

  /// The [T] for code without a `BuildContext`: inside a `Scope` factory,
  /// the one that scope or an ancestor provides; otherwise the app-wide
  /// instance. In widgets use `of(context)`.
  T read() {
    final scoped = _scopedLookup?.call(this);
    if (scoped != null) return scoped as T;
    return instance;
  }

  /// The app-wide instance, created on first use.
  T get instance {
    final family = _family;
    if (family != null) return family._instanceFor(_key, create);
    final existing = _instance;
    if (existing != null && !_isDisposed(existing)) return existing;
    final created = create();
    _instance = created;
    _live.add(this);
    _afterCreate(created, autoDispose, () {
      if (identical(_instance, created)) reset();
    }, keepFor);
    return created;
  }

  /// Whether the app-wide instance exists.
  bool get hasInstance {
    final family = _family;
    if (family != null) {
      final member = family._instances[_key];
      return member != null && !_isDisposed(member);
    }
    final existing = _instance;
    return existing != null && !_isDisposed(existing);
  }

  /// Disposes the app-wide instance (when [Disposable]) and forgets it; the
  /// next read creates a new one.
  void reset() {
    final family = _family;
    if (family != null) {
      family.reset(_key);
      return;
    }
    final existing = _instance;
    _instance = null;
    _live.remove(this);
    if (existing is Disposable) existing.dispose();
  }

  /// [reset] for every reference and family with an app-wide instance
  /// (test `tearDown`). A `dispose` that throws does not stop the others:
  /// all are reset, then the first error is rethrown.
  static void resetAll() => resetStoreRefsExcept(const {});

  /// Calls [body] with [T] as its type argument, for scope lookups.
  R withType<R>(R Function<X extends Object>() body) => body<T>();

  @override
  bool operator ==(Object other) =>
      other is StoreRef<T> &&
      (identical(this, other) ||
          (_family != null &&
              identical(_family, other._family) &&
              _key == other._key));

  @override
  int get hashCode =>
      _family == null ? identityHashCode(this) : Object.hash(_family, _key);

  @override
  String toString() => _family != null
      ? 'StoreRef<$T>($_key)'
      : tag != null
      ? 'StoreRef<$T>(tag: $tag)'
      : 'StoreRef<$T>';
}

/// One app-wide store per key, made by [StoreRef.family] (FR-74).
///
/// ```dart
/// final product = StoreRef.family((String id) => ProductStore(id));
/// product('p1').of(context);           // nearest Scope's member, else app-wide
/// Scope(create: [product.create], ...) // one family for this subtree
/// product.reset('p1');
/// ```
final class StoreFamilyRef<K, T extends Object> {
  StoreFamilyRef._(this.create, this.autoDispose, [this.keepFor]);

  /// Makes a new [T] for a key. Pass it to `Scope(create: [...])` to give a
  /// subtree its own members.
  final T Function(K key) create;

  /// Whether app-wide members are disposed once nothing listens to them.
  final bool autoDispose;

  /// How long an app-wide member is kept after its last listener left.
  final Duration? keepFor;

  final Map<Object?, Object> _instances = {};

  static final Set<StoreFamilyRef<Object?, Object>> _live = {};

  /// The reference for [key]. Equal keys give equal references that share
  /// one app-wide member.
  StoreRef<T> call(K key) => StoreRef<T>._member(
    () => create(key),
    this as StoreFamilyRef<Object?, T>,
    key,
  );

  /// [create] without the type check its declared type `T Function(K)`
  /// needs through a `StoreFamilyRef<Object?, T>` reference.
  Function get _create => create;

  /// Keys that currently have an app-wide member.
  Iterable<K> get keys => [
    for (final e in _instances.entries)
      if (!_isDisposed(e.value)) e.key as K,
  ];

  T _instanceFor(Object? key, T Function() make) {
    final existing = _instances[key];
    if (existing != null && !_isDisposed(existing)) return existing as T;
    final created = make();
    _instances[key] = created;
    _live.add(this as StoreFamilyRef<Object?, Object>);
    _afterCreate(created, autoDispose, () {
      if (identical(_instances[key], created)) reset(key as K);
    }, keepFor);
    return created;
  }

  /// Disposes and forgets the app-wide member for [key], if any.
  void reset(K key) {
    final existing = _instances.remove(key);
    if (_instances.isEmpty) _live.remove(this);
    if (existing is Disposable) existing.dispose();
  }

  /// Disposes and forgets every app-wide member. A `dispose` that throws
  /// does not stop the others: all are reset, then the first error is
  /// rethrown.
  void resetAll() {
    Object? firstError;
    StackTrace? firstStack;
    for (final key in List.of(_instances.keys)) {
      try {
        reset(key as K);
      } catch (error, stackTrace) {
        if (firstError == null) {
          firstError = error;
          firstStack = stackTrace;
        }
      }
    }
    final error = firstError;
    if (error != null) Error.throwWithStackTrace(error, firstStack!);
  }

  @override
  String toString() => 'StoreRef.family<$K, $T>';
}

/// Whether a cached instance was disposed from outside (say by a `Scope`
/// given `() => ref.instance`): it is then treated as missing and a new one
/// is created on the next read.
@pragma('vm:prefer-inline')
bool _isDisposed(Object instance) => instance is _Base<Object?>
    ? instance._disposed
    : instance is _LeanBase && instance.isDisposed;

/// After a [StoreRef] creates [created]: onReady once, and with
/// [autoDispose] a reset once nothing listens (FR-74).
void _afterCreate(
  Object created,
  bool autoDispose,
  void Function() release, [
  Duration? keepFor,
]) {
  if (created is _StoreCore<Object?>) scheduleMicrotask(created._markReady);
  if (!autoDispose || created is! _Base<Object?>) return;
  void check() {
    if (!created._disposed && !created._hasListeners) release();
  }

  _anyWhenUnwatched = true;
  if (keepFor == null) {
    _whenUnwatched[created] = () => scheduleMicrotask(check);
    scheduleMicrotask(check);
    return;
  }
  // Kept for [keepFor] after the last listener left; a listener coming
  // back in time keeps it, and the wait restarts when it leaves again.
  Timer? timer;
  void wait() {
    timer?.cancel();
    timer = Timer(keepFor, check);
  }

  _whenUnwatched[created] = wait;
  wait();
}

/// The tags of tagged references' factories (each tagged reference gets
/// its own factory function, so a `Scope` can tell it apart).
/// Created by the first one, so an app without tagged references links
/// none of this.
Expando<Object>? _refTags;

T Function() _taggedFactory<T>(T Function() create, Object tag) {
  T made() => create();
  (_refTags ??= Expando('lucia.refTag'))[made] = tag;
  return made;
}

/// The tag of a tagged [StoreRef] whose `create` is [factory], or null.
/// For `flutter_lucia`'s `Scope`; not exported from `lucia.dart`.
Object? storeRefTag(Function factory) => _refTags?[factory];

/// Sets how `StoreRef.read` finds a store in the `Scope` being created. For
/// `flutter_lucia`; not exported from `lucia.dart`.
void setStoreRefScopedLookup(Object? Function(StoreRef<Object> ref)? lookup) =>
    StoreRef._scopedLookup = lookup;

/// Whether [ref] belongs to a family, and its key. For `flutter_lucia`; not
/// exported from `lucia.dart`.
(bool keyed, Object? key) storeRefKey(StoreRef<Object> ref) =>
    (ref._family != null, ref._key);

/// The `create` function of the family [ref] belongs to, or null for a
/// plain reference. For `flutter_lucia` overrides; not exported from
/// `lucia.dart`.
Function? storeRefFamilyCreate(StoreRef<Object> ref) => ref._family?._create;

/// Every app-wide instance held right now by a [StoreRef] or a
/// [StoreFamilyRef] member, compared by identity. For `lucia_test`; not
/// exported from `lucia.dart`.
Set<Object> storeRefInstances() {
  final found = Set<Object>.identity();
  for (final ref in StoreRef._live) {
    final instance = ref._instance;
    if (instance != null) found.add(instance);
  }
  for (final family in StoreFamilyRef._live) {
    found.addAll(family._instances.values);
  }
  return found;
}

/// Resets (disposes and forgets) every app-wide [StoreRef] instance and
/// family member that is not in [keep]; the next read creates a new one.
/// Every reset runs even when a `dispose` throws; the first error is
/// rethrown at the end. For `lucia_test`; not exported from `lucia.dart`.
void resetStoreRefsExcept(Set<Object> keep) {
  Object? firstError;
  StackTrace? firstStack;
  void guarded(void Function() reset) {
    try {
      reset();
    } catch (error, stackTrace) {
      if (firstError == null) {
        firstError = error;
        firstStack = stackTrace;
      }
    }
  }

  for (final ref in List.of(StoreRef._live)) {
    final instance = ref._instance;
    if (instance == null || !keep.contains(instance)) guarded(ref.reset);
  }
  for (final family in List.of(StoreFamilyRef._live)) {
    for (final entry in List.of(family._instances.entries)) {
      if (!keep.contains(entry.value)) {
        guarded(() => family.reset(entry.key));
      }
    }
  }
  final error = firstError;
  if (error != null) Error.throwWithStackTrace(error, firstStack!);
}
