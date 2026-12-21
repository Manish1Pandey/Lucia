/// Disposers registered by [owned], keyed by the factory it returned.
/// Created by the first [owned], so an app without one links none of it.
Expando<void Function(Object)>? _disposers;

/// A `Scope.create` entry for an object that is not a `Disposable` (a
/// database, a socket, a controller from another package): [dispose] runs
/// with the object when the `Scope` goes away (Provider's `dispose:`,
/// GetX's `onClose`).
///
/// ```dart
/// Scope(
///   create: [owned(Database.open, (db) => db.close())],
///   child: const App(),
/// )
/// ```
///
/// The entry is read like any other: `context.of<Database>()`. The
/// object is created lazily (or at mount with `lazy: false`) and
/// [dispose] runs only if it was created. A `Disposable` object needs no
/// `owned`: the scope already disposes it.
T Function() owned<T extends Object>(
  T Function() create,
  void Function(T value) dispose,
) {
  T factory() => create();
  (_disposers ??= Expando('lucia.owned'))[factory] = (Object value) =>
      dispose(value as T);
  return factory;
}

/// The disposer [owned] registered for [factory], or null. Used by `Scope`.
void Function(Object)? ownedDisposerFor(Function factory) =>
    _disposers?[factory];
