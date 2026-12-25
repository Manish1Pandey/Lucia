import 'package:flutter/widgets.dart';

import 'package:lucia/src/core.dart';

/// A store whose state survives the operating system killing the app
/// (Flutter state restoration), when it is listed in a [RestoreStores]
/// widget. Unlike `Persist`, nothing goes to disk: the value rides in the
/// OS restoration bucket, so it comes back only after a system restart of
/// the app, and only when the app has a `restorationScopeId`.
///
/// ```dart
/// class CartStore extends Store<List<String>> with Restore<List<String>> {
///   CartStore() : super(const []);
///   @override
///   String get restoreKey => 'cart';
///   @override
///   Object? toRestorable(List<String> state) => state;
///   @override
///   List<String> fromRestorable(Object? data) => [
///     for (final item in data! as List) item as String,
///   ];
/// }
/// ```
///
/// The encoded value must be what Flutter's standard message codec
/// accepts: `null`, `bool`, `int`, `double`, `String`, and lists and maps
/// of those.
mixin Restore<T> on Store<T> {
  /// The name this store's value is saved under. Unique within one
  /// [RestoreStores].
  String get restoreKey;

  /// The value to save for [state].
  Object? toRestorable(T state);

  /// The state for what [toRestorable] saved.
  T fromRestorable(Object? data);

  /// Puts the saved [data] back. Called by [RestoreStores]. When
  /// [fromRestorable] throws (data saved by an older app version), the
  /// state stays as it is and the error is reported as `<restore>`.
  void restoreFrom(Object? data) {
    try {
      set(fromRestorable(data));
    } catch (error, stack) {
      try {
        action<void>(
          '<restore>',
          () => Error.throwWithStackTrace(error, stack),
        );
      } catch (_) {}
    }
  }
}

/// Saves the [Restore] stores in [stores] in the OS restoration bucket
/// under [restorationId] and puts them back after process death.
///
/// ```dart
/// RestoreStores(
///   restorationId: 'shop',
///   stores: (context) => [context.of<CartStore>()],
///   child: const ShopPage(),
/// )
/// ```
///
/// Place it below the `Scope` that provides the stores and below a
/// restoration scope (`MaterialApp(restorationScopeId: 'app')` or
/// `WidgetsApp`'s). One element, nothing rebuilt on a change.
class RestoreStores extends StatefulWidget {
  /// Creates the restoring widget.
  const RestoreStores({
    super.key,
    required this.restorationId,
    required this.stores,
    required this.child,
  });

  /// The id in the restoration bucket (unique among siblings).
  final String restorationId;

  /// The stores to save and restore. Called once, when first mounted.
  final List<Restore<Object?>> Function(BuildContext context) stores;

  /// The subtree, not rebuilt by store changes.
  final Widget child;

  @override
  State<RestoreStores> createState() => _RestoreStoresState();
}

class _RestoreStoresState extends State<RestoreStores> with RestorationMixin {
  late final _StoresProperty _property = _StoresProperty(
    widget.stores(context),
  );

  bool _propertyCreated = false;

  @override
  String? get restorationId => widget.restorationId;

  // RestorationMixin.dispose only removes its own listener from the
  // property; it never disposes it, so the store listeners stay unless
  // the property is disposed here.
  @override
  void dispose() {
    if (_propertyCreated) _property.dispose();
    super.dispose();
  }

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    _propertyCreated = true;
    registerForRestoration(_property, 'stores');
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _StoresProperty extends RestorableProperty<Map<Object?, Object?>> {
  _StoresProperty(this._stores);

  final List<Restore<Object?>> _stores;
  bool _default = false;

  Map<Object?, Object?> _snapshot() => {
    for (final store in _stores)
      store.restoreKey: store.toRestorable(store.peek),
  };

  @override
  Map<Object?, Object?> createDefaultValue() {
    _default = true;
    return _snapshot();
  }

  @override
  Map<Object?, Object?> fromPrimitives(Object? data) =>
      Map<Object?, Object?>.of(data! as Map<Object?, Object?>);

  @override
  void initWithValue(Map<Object?, Object?> value) {
    _unlisten();
    if (!_default) {
      for (final store in _stores) {
        if (value.containsKey(store.restoreKey)) {
          store.restoreFrom(value[store.restoreKey]);
        }
      }
    }
    _default = false;
    for (final store in _stores) {
      store.addListener(notifyListeners);
    }
  }

  void _unlisten() {
    for (final store in _stores) {
      store.removeListener(notifyListeners);
    }
  }

  @override
  Object? toPrimitives() => _snapshot();

  @override
  bool get enabled => true;

  @override
  void dispose() {
    _unlisten();
    super.dispose();
  }
}
