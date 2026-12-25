import 'package:flutter/widgets.dart';

import 'package:lucia/src/core.dart';

/// Cells that belong to a `State`, disposed with it: no `dispose` to
/// write and no `lucia_store_not_disposed` lint to silence.
///
/// ```dart
/// class _FormState extends State<FormPage> with CellsState {
///   late final name = cell('');
///   late final tags = listCell<String>();
///   late final valid = own(Derived(() => name.state.isNotEmpty));
///   ...
/// }
/// ```
///
/// This mixin only owns and disposes. To make `build` reactive without a
/// [Watch], extend [WatchStatefulWidget] instead of `StatefulWidget`, or
/// wrap the part that reads in a [Watch].
mixin CellsState<W extends StatefulWidget> on State<W> {
  final List<Disposable> _owned = [];

  /// Registers [value] (a `Derived`, `Mutation`, store or any
  /// [Disposable]) to be disposed with this State, and returns it.
  T own<T extends Disposable>(T value) {
    _owned.add(value);
    return value;
  }

  /// A [Cell] holding [initial], disposed with this State.
  Cell<T> cell<T>(T initial, {String? label}) =>
      own(Cell<T>(initial, label: label));

  /// A [ListCell], disposed with this State.
  ListCell<E> listCell<E>([Iterable<E> initial = const []]) =>
      own(ListCell<E>(initial));

  /// A [SetCell], disposed with this State.
  SetCell<E> setCell<E>([Iterable<E> initial = const []]) =>
      own(SetCell<E>(initial));

  /// A [MapCell], disposed with this State.
  MapCell<K, V> mapCell<K, V>([Map<K, V> initial = const {}]) =>
      own(MapCell<K, V>(initial));

  /// Disposes every owned object, newest first. One whose `dispose`
  /// throws does not stop the rest: all are disposed, `super.dispose()`
  /// runs, and the first error is rethrown at the end.
  @override
  void dispose() {
    Object? firstError;
    StackTrace? firstStack;
    try {
      for (final owned in _owned.reversed) {
        try {
          owned.dispose();
        } catch (error, stack) {
          if (firstError == null) {
            firstError = error;
            firstStack = stack;
          }
        }
      }
      _owned.clear();
    } finally {
      super.dispose();
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
  }
}
