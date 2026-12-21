import 'package:flutter/widgets.dart';
import 'package:lucia/lucia.dart';

import 'watch.dart' show Watch;

/// A [Cell] local to one spot in the tree: made from [initial] when the
/// widget is first built, kept while it stays mounted (a parent rebuild
/// does not reset it), disposed with it. [builder] runs again when the
/// cell (or any other store it reads) changes. No `StatefulWidget`, no
/// [Watch] and no `dispose` to write.
///
/// ```dart
/// CellBuilder(0, (context, count) => TextButton(
///   onPressed: () => count.value++,
///   child: Text('Tapped $count times'),
/// ))
/// ```
///
/// A later [initial] from a new parent build is ignored, as with a
/// `TextField`'s `initialValue`; give a new [Key] to start again.
class CellBuilder<T> extends StatefulWidget {
  /// Holds a cell starting at [initial] for [builder].
  const CellBuilder(this.initial, this.builder, {super.key});

  /// The cell's first value.
  final T initial;

  /// Builds the subtree from the cell. Store reads here are tracked.
  final Widget Function(BuildContext context, Cell<T> cell) builder;

  @override
  State<CellBuilder<T>> createState() => _CellBuilderState<T>();
}

class _CellBuilderState<T> extends State<CellBuilder<T>> {
  late final Cell<T> _cell = Cell<T>(widget.initial);

  @override
  Widget build(BuildContext context) =>
      Watch((context) => widget.builder(context, _cell));

  @override
  void dispose() {
    _cell.dispose();
    super.dispose();
  }
}
