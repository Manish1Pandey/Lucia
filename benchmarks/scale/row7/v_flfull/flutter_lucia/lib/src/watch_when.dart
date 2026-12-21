import 'package:flutter/widgets.dart';

import 'package:lucia/src/core.dart';

import 'debug_checks.dart';
import 'watch_widget.dart' show TrackedCore;

/// A [Watch] that rebuilds only when `when(previous, next)` says so
/// (flutter_bloc's `buildWhen`): "only when the count goes up", "only when
/// the list grows".
///
/// [select] reads stores (tracked); every time what it read changes it is
/// run again and [when] compares the last value with the new one. The
/// builder gets the latest value as its argument.
///
/// ```dart
/// WatchWhen<int>(
///   select: (context) => context.of<CartStore>().state.length,
///   when: (previous, next) => next > previous,
///   builder: (context, count) => Text('$count items'),
/// )
/// ```
///
/// Read stores through [select], not inside [builder]: a store read in the
/// builder is tracked like in [Watch] and rebuilds it on every change.
class WatchWhen<T> extends StatefulWidget {
  /// Creates a filtered watcher.
  const WatchWhen({
    super.key,
    required this.select,
    required this.when,
    required this.builder,
  });

  /// Reads the value to compare. Reads of `.state` / `.select` are tracked.
  final T Function(BuildContext context) select;

  /// Whether to rebuild for the change from `previous` to `next`. Not
  /// called for the first value.
  final bool Function(T previous, T next) when;

  /// Builds the subtree from the latest selected value.
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<WatchWhen<T>> createState() => _WatchWhenState<T>();
}

class _WatchWhenState<T> extends State<WatchWhen<T>> {
  late final TrackedCore _core = TrackedCore(
    context as Element,
    warnIfNoReads: false,
  );
  late final Tracker _selector = Tracker(_onSelectedStale);
  late T _value;
  bool _started = false;

  void _onSelectedStale() {
    if (!mounted) return;
    final previous = _value;
    final next = _selector.track(() => widget.select(context));
    _value = next;
    if (next == previous) return;
    if (widget.when(previous, next)) _core.requestRebuild();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    assert(debugInstallLuciaChecks());
    _core.updateVisibility();
  }

  @override
  void activate() {
    super.activate();
    _core.activate();
  }

  @override
  void didUpdateWidget(WatchWhen<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new parent build re-reads the value without asking `when`.
    _value = _selector.track(() => widget.select(context));
  }

  Widget _build(BuildContext context) {
    if (!_started) {
      _started = true;
      _value = _selector.track(() => widget.select(context));
    }
    return widget.builder(context, _value);
  }

  @override
  Widget build(BuildContext context) => _core.run(_build, context);

  @override
  void dispose() {
    _selector.unsubscribe();
    _core.dispose();
    super.dispose();
  }
}
