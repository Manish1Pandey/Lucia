import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:lucia/lucia.dart';

import 'watch.dart' show Watch;

/// A pull-to-refresh view of async data: `store.state.when(...)` with
/// `keepData: true`, so the list stays on screen while it reloads, under
/// a pull indicator of its own (no Material or Cupertino import needed).
/// It rebuilds by itself: no [Watch] or `WatchWidget` around it.
///
/// ```dart
/// AsyncRefresh(
///   orders, // an AsyncCell<List<Order>>
///   loading: () => const Spinner(),
///   error: (e) => Text('$e'),
///   data: OrderList.new,
/// )
/// ```
///
/// Pulling down past the top and letting go calls [onRefresh]; without
/// it, `reload()` of an `AsyncCell`, `AsyncDerived` or
/// `PersistedAsyncCell`, or `refetch()` of a `QueryCell`. For another
/// store, pass [onRefresh] (`store.refresh`). The indicator spins until
/// that future completes.
///
/// [data] must build a vertical scrollable (a `ListView`). [loading],
/// [error] and [empty] are placed in a scroll view that fills the space,
/// so a failed or empty load can be pulled again too. Without [loading] a
/// centred spinner shows; without [error], the error as centred text.
/// [empty], when given, is used for loaded data that is null or an empty
/// list, map or string. [color] tints the spinners (default: the text
/// colour around it).
class AsyncRefresh<T> extends StatelessWidget {
  /// Shows [store] with pull-to-refresh, keeping its data while reloading.
  const AsyncRefresh(
    this.store, {
    super.key,
    required this.data,
    this.loading,
    this.error,
    this.empty,
    this.onRefresh,
    this.color,
  }) : assert(
         onRefresh != null ||
             store is AsyncCell ||
             store is AsyncDerived ||
             store is PersistedAsyncCell ||
             store is QueryCell,
         'AsyncRefresh: pass onRefresh for this store (e.g. store.refresh).',
       );

  /// The async state to show, read (and followed) on every build.
  final Readable<Async<T>> store;

  /// Builds the loaded data, also while a reload runs. Must be scrollable.
  final Widget Function(T data) data;

  /// The first load, before any data. Optional.
  final Widget Function()? loading;

  /// A failed load. Optional.
  final Widget Function(Object error)? error;

  /// Loaded data that is null or empty. Optional.
  final Widget Function()? empty;

  /// What a pull runs. Optional for the stores listed in the class comment.
  final Future<void> Function()? onRefresh;

  /// The spinners' colour; default: the surrounding text colour.
  final Color? color;

  Future<void> _refresh() {
    final custom = onRefresh;
    if (custom != null) return custom();
    return switch (store) {
      final AsyncCell<Object?> s => s.reload(),
      final AsyncDerived<Object?, Object?> s => s.reload(),
      final PersistedAsyncCell<Object?> s => s.reload(),
      final QueryCell<Object?, Object?> s => s.refetch(),
      _ => Future<void>.value(),
    };
  }

  static Widget _fill(Widget child) => CustomScrollView(
    physics: const AlwaysScrollableScrollPhysics(),
    slivers: [SliverFillRemaining(child: child)],
  );

  @override
  Widget build(BuildContext context) {
    final empty = this.empty;
    return _Pull(
      onRefresh: _refresh,
      color: color,
      child: Watch(
        (_) => store.state.when(
          loading: () =>
              _fill(loading?.call() ?? Center(child: _Spinner(color: color))),
          error: (e) => _fill(error?.call(e) ?? Center(child: Text('$e'))),
          empty: empty == null ? null : () => _fill(empty()),
          data: data,
          keepData: true,
        ),
      ),
    );
  }
}

/// Distance to pull past the top before letting go refreshes.
const double _trigger = 80;

/// Follows pulls past the top of [child]'s scrollable and shows the
/// indicator; its own State, so a pull does not rebuild [child].
class _Pull extends StatefulWidget {
  const _Pull({
    required this.onRefresh,
    required this.color,
    required this.child,
  });

  final Future<void> Function() onRefresh;
  final Color? color;
  final Widget child;

  @override
  State<_Pull> createState() => _PullState();
}

class _PullState extends State<_Pull> {
  double _drag = 0; // how far past the top, while the finger is down
  bool _dragging = false;
  bool _refreshing = false;

  void _setDrag(double value) {
    if (value != _drag) setState(() => _drag = value);
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical || _refreshing) {
      return false;
    }
    final atTop = n.metrics.pixels <= n.metrics.minScrollExtent;
    switch (n) {
      case ScrollStartNotification(dragDetails: _?) when atTop:
        _dragging = true;
      // Bouncing physics (iOS): the list itself moves past the top.
      case ScrollUpdateNotification(:final dragDetails) when _dragging:
        if (dragDetails == null) {
          unawaited(_release());
        } else {
          _setDrag(math.max(0, n.metrics.minScrollExtent - n.metrics.pixels));
        }
      // Clamping physics (Android): the list stays, the drag overscrolls.
      case OverscrollNotification(dragDetails: _?, :final overscroll)
          when _dragging && overscroll < 0:
        _setDrag(_drag - overscroll);
      case ScrollEndNotification() when _dragging:
        unawaited(_release());
      default:
        break;
    }
    return false;
  }

  Future<void> _release() async {
    _dragging = false;
    if (_drag < _trigger) {
      _setDrag(0);
      return;
    }
    setState(() => _refreshing = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() {
          _refreshing = false;
          _drag = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _refreshing ? 1.0 : math.min(1.0, _drag / _trigger);
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: widget.child,
        ),
        if (_refreshing || _drag > 0)
          Positioned(
            top: _refreshing ? 16 : math.min(_drag, _trigger) / 2,
            left: 0,
            right: 0,
            child: Center(
              child: Semantics(
                label: _refreshing ? 'Refreshing' : 'Pull to refresh',
                child: Container(
                  width: 36,
                  height: 36,
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFFFFFF),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(color: Color(0x33000000), blurRadius: 4),
                    ],
                  ),
                  child: _refreshing
                      ? _Spinner(color: widget.color)
                      : CustomPaint(
                          painter: _Arc(
                            _colorOf(context, widget.color),
                            0,
                            progress * 0.8,
                          ),
                        ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

Color _colorOf(BuildContext context, Color? color) =>
    color ??
    DefaultTextStyle.of(context).style.color ??
    const Color(0xFF444444);

/// A turning arc: the default first-load spinner and the refresh spinner.
class _Spinner extends StatefulWidget {
  const _Spinner({required this.color});

  final Color? color;

  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turns = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _turns.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 20,
    child: RotationTransition(
      turns: _turns,
      child: CustomPaint(
        painter: _Arc(_colorOf(context, widget.color), 0, 0.75),
      ),
    ),
  );
}

/// An arc from [start] for [sweep], both in turns.
class _Arc extends CustomPainter {
  const _Arc(this.color, this.start, this.sweep);

  final Color color;
  final double start;
  final double sweep;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Offset.zero & size,
      (start - 0.25) * 2 * math.pi,
      sweep * 2 * math.pi,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_Arc old) =>
      old.color != color || old.start != start || old.sweep != sweep;
}
