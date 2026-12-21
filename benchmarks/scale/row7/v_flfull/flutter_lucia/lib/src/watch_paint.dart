import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:lucia/src/core.dart';

/// Paints with a canvas and repaints, without rebuilding, when a store it
/// read while painting changes. Meant for charts, gauges and animation
/// driven by a store: the widget tree above and below is not touched.
///
/// ```dart
/// WatchPaint(
///   size: const Size(200, 100),
///   paint: (canvas, size) {
///     final level = meter.state;                 // tracked
///     canvas.drawRect(Offset.zero & Size(size.width * level, size.height),
///         Paint()..color = const Color(0xFF2E7D32));
///   },
/// )
/// ```
class WatchPaint extends StatefulWidget {
  /// Creates a painter that repaints when a store it read changes.
  const WatchPaint({
    super.key,
    required this.paint,
    this.size = Size.zero,
    this.child,
    this.isComplex = false,
    this.willChange = false,
  });

  /// Draws on `canvas` within `size`. Reads of `.state` / `.select` here
  /// are tracked: a change schedules a repaint, not a rebuild.
  final void Function(Canvas canvas, Size size) paint;

  /// The size when there is no [child] (like `CustomPaint.size`).
  final Size size;

  /// Painted on top of what [paint] draws; built once, not by repaints.
  final Widget? child;

  /// Hint that painting is expensive (`CustomPaint.isComplex`).
  final bool isComplex;

  /// Hint that painting changes on every frame (`CustomPaint.willChange`).
  final bool willChange;

  @override
  State<WatchPaint> createState() => _WatchPaintState();
}

class _Repaint extends ChangeNotifier {
  void ping() => notifyListeners();
}

class _WatchPainter extends CustomPainter {
  _WatchPainter(this._state) : super(repaint: _state._repaint);
  final _WatchPaintState _state;

  @override
  void paint(Canvas canvas, Size size) {
    final draw = _state.widget.paint;
    _state._tracker.track(() => draw(canvas, size));
  }

  @override
  bool shouldRepaint(_WatchPainter oldDelegate) => true;
}

class _WatchPaintState extends State<WatchPaint> {
  final _Repaint _repaint = _Repaint();
  late final Tracker _tracker = Tracker(_onStale);
  late final _WatchPainter _painter = _WatchPainter(this);
  bool _scheduled = false;

  void _onStale() {
    if (!mounted || _scheduled) return;
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      _scheduled = true;
      binding.addPostFrameCallback((_) {
        _scheduled = false;
        if (mounted) _repaint.ping();
      });
    } else {
      _repaint.ping();
    }
  }

  @override
  void didUpdateWidget(WatchPaint oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The painter object is reused, so a new paint function needs a nudge.
    if (!identical(oldWidget.paint, widget.paint)) _repaint.ping();
  }

  @override
  void dispose() {
    _tracker.unsubscribe();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _painter,
    size: widget.size,
    isComplex: widget.isComplex,
    willChange: widget.willChange,
    child: widget.child,
  );
}
