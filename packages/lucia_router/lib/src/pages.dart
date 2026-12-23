part of 'router.dart';

// The routes, transitions, sheets, snack bars and the default not-found
// page, written with package:flutter/widgets.dart only: lucia_router does
// not depend on a UI kit, and apps keep using theirs (Material, Cupertino
// or their own) for what they put inside.

// ------------------------------------------------------------------ style

/// Colours and shapes of what lucia_router draws itself: the default sheet
/// frame, snack bars, the dialog and sheet barrier, the default not-found
/// page and the backdrop of Android page transitions.
///
/// Colours left null follow the platform brightness. Give your theme's
/// colours to match it:
///
/// ```dart
/// final nav = Nav(
///   screens: [home],
///   style: const NavStyle(surface: Color(0xFFFFFBFE)),
/// );
/// ```
@immutable
final class NavStyle {
  /// The look of lucia_router's own pieces; see the fields.
  const NavStyle({
    this.platform,
    this.surface,
    this.onSurface,
    this.barrier = const Color(0x8A000000),
    this.snackBackground,
    this.snackForeground,
    this.snackAction,
    this.textStyle,
    this.sheetMaxWidth = 640,
    this.sheetRadius = 28,
    this.sheetFrame,
  });

  /// The platform whose page transitions `ScreenTransition.platform` uses;
  /// null follows the device (`defaultTargetPlatform`).
  ///
  /// iOS and macOS: a horizontal slide with the edge swipe back gesture.
  /// Android: a fade-forward slide with the predictive back gesture.
  /// Windows, Linux and Fuchsia: a zoom.
  final TargetPlatform? platform;

  /// Background of sheets, of the not-found page and behind Android page
  /// transitions.
  final Color? surface;

  /// Text on [surface].
  final Color? onSurface;

  /// The barrier behind dialogs and sheets.
  final Color barrier;

  /// Snack bar background.
  final Color? snackBackground;

  /// Snack bar text.
  final Color? snackForeground;

  /// Snack bar action label.
  final Color? snackAction;

  /// Merged into the text style of sheets, snack bars and the not-found
  /// page.
  final TextStyle? textStyle;

  /// The widest a sheet gets; it is centred on wider screens.
  final double sheetMaxWidth;

  /// Radius of a sheet's top corners.
  final double sheetRadius;

  /// Replaces the sheet's default frame (background, top corners, shadow).
  /// lucia_router still positions, animates and drags the sheet. For content
  /// that needs a Material ancestor:
  /// `sheetFrame: (context, child) => Material(child: child)`.
  final Widget Function(BuildContext context, Widget child)? sheetFrame;

  TargetPlatform get _platform => platform ?? defaultTargetPlatform;

  bool _dark(BuildContext context) =>
      MediaQuery.maybePlatformBrightnessOf(context) == Brightness.dark;

  Color _surface(BuildContext context) =>
      surface ??
      (_dark(context) ? const Color(0xFF1D1B20) : const Color(0xFFF7F2FA));

  Color _onSurface(BuildContext context) =>
      onSurface ??
      (_dark(context) ? const Color(0xFFE6E0E9) : const Color(0xFF1D1B20));

  Color _snackBackground(BuildContext context) =>
      snackBackground ??
      (_dark(context) ? const Color(0xFFE6E0E9) : const Color(0xFF322F35));

  Color _snackForeground(BuildContext context) =>
      snackForeground ??
      (_dark(context) ? const Color(0xFF322F35) : const Color(0xFFF5EFF7));

  Color _snackAction(BuildContext context) =>
      snackAction ??
      (_dark(context) ? const Color(0xFF6750A4) : const Color(0xFFD0BCFF));

  TextStyle _text(BuildContext context, Color color) => TextStyle(
    color: color,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.43,
    letterSpacing: 0.25,
    decoration: TextDecoration.none,
  ).merge(textStyle);
}

NavStyle _styleOf(BuildContext context) =>
    context.getInheritedWidgetOfExactType<_NavScope>()?.nav.style ??
    const NavStyle();

// ------------------------------------------------------- platform pages

enum _Motion { cupertino, fadeForwards, zoom }

_Motion _motionFor(TargetPlatform platform) => switch (platform) {
  TargetPlatform.iOS || TargetPlatform.macOS => _Motion.cupertino,
  TargetPlatform.android => _Motion.fadeForwards,
  TargetPlatform.fuchsia ||
  TargetPlatform.linux ||
  TargetPlatform.windows => _Motion.zoom,
};

/// The page for `ScreenTransition.platform` and `ScreenKind.fullscreenDialog`.
final class _PlatformRoute extends PageRoute<Object?>
    with _LuciaRoute<Object?> {
  _PlatformRoute({
    required RouteSettings super.settings,
    required this.builder,
    required this.style,
    super.fullscreenDialog,
    ScreenBase? screen,
  }) : _opaque = screen?.opaque ?? true,
       _maintainState = screen?.maintainState ?? true,
       _barrierColor = screen?.barrierColor,
       _barrierDismissible = screen?.barrierDismissible ?? false;

  final WidgetBuilder builder;
  final NavStyle style;
  final bool _opaque;
  final bool _maintainState;
  final Color? _barrierColor;
  final bool _barrierDismissible;

  _Motion get _motion => _motionFor(style._platform);

  @override
  Duration get transitionDuration => switch (_motion) {
    _Motion.cupertino => const Duration(milliseconds: 500),
    _Motion.fadeForwards => const Duration(milliseconds: 450),
    _Motion.zoom => const Duration(milliseconds: 300),
  };

  @override
  bool get opaque => _opaque;

  @override
  Color? get barrierColor => _barrierColor;

  @override
  bool get barrierDismissible => _barrierDismissible;

  @override
  String? get barrierLabel => _barrierDismissible ? 'Dismiss' : null;

  @override
  bool get maintainState => _maintainState;

  // The page below moves only with a page of the same kind; a full-screen
  // dialog or a see-through page comes over a still page.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      nextRoute is _PlatformRoute &&
      !nextRoute.fullscreenDialog &&
      nextRoute.opaque;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: builder(context),
  );

  // The last transition built and what it was built from. The navigator
  // asks for the transitions again on every animation tick, wrapping the
  // same page in a new gesture listener each time. Lucia's transitions
  // animate themselves, so while their inputs stay the same the same widget
  // is returned and nothing under it rebuilds.
  Widget? _transition;
  Object? _transitionInputs;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Only Flutter's own wrapper (a ListenableBuilder around the page) is
    // known to be equivalent from one tick to the next.
    if (child is! ListenableBuilder) {
      return _buildTransitions(context, animation, secondaryAnimation, child);
    }
    final inputs = (
      animation,
      secondaryAnimation,
      child.child,
      child.listenable,
      _motion,
      _motion == _Motion.fadeForwards ? style._surface(context) : null,
      _motion == _Motion.cupertino && popGestureInProgress,
    );
    final last = _transition;
    if (last != null && inputs == _transitionInputs) return last;
    _transitionInputs = inputs;
    return _transition = _buildTransitions(
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }

  Widget _buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (fullscreenDialog) {
      return _SlideUpMotion(
        animation: animation,
        cupertino: _motion == _Motion.cupertino,
        child: child,
      );
    }
    return switch (_motion) {
      _Motion.cupertino => _CupertinoMotion(
        route: this,
        animation: animation,
        secondary: secondaryAnimation,
        linear: popGestureInProgress,
        child: child,
      ),
      _Motion.fadeForwards => _AndroidMotion(
        route: this,
        animation: animation,
        secondary: secondaryAnimation,
        backdrop: style._surface(context),
        child: child,
      ),
      _Motion.zoom => _ZoomMotion(
        animation: animation,
        secondary: secondaryAnimation,
        child: child,
      ),
    };
  }

  // ----------------------------------------------- iOS edge swipe back

  void _swipeStart() => navigator!.didStartUserGesture();

  /// [delta] is the drag as a fraction of the page width, towards closing.
  void _swipeUpdate(double delta) => controller!.value -= delta;

  /// [velocity] is in page widths per second, towards closing.
  void _swipeEnd(double velocity) {
    final controller = this.controller!;
    final navigator = this.navigator!;
    const curve = Curves.fastLinearToSlowEaseIn;
    final stay = velocity.abs() >= 1.0 ? velocity <= 0 : controller.value > 0.5;
    if (stay) {
      final ms = math.min((800 * (1 - controller.value)).floor(), 300);
      controller.animateTo(
        1.0,
        duration: Duration(milliseconds: ms),
        curve: curve,
      );
    } else {
      navigator.pop();
      if (controller.isAnimating) {
        final ms = (800 * controller.value).floor();
        controller.animateBack(
          0.0,
          duration: Duration(milliseconds: ms),
          curve: curve,
        );
      }
    }
    if (controller.isAnimating) {
      late final AnimationStatusListener done;
      done = (_) {
        navigator.didStopUserGesture();
        controller.removeStatusListener(done);
      };
      controller.addStatusListener(done);
    } else {
      navigator.didStopUserGesture();
    }
  }
}

/// Keeps curved animations for a transition and disposes them.
mixin _Curves<W extends StatefulWidget> on State<W> {
  final _owned = <CurvedAnimation>[];

  Animation<double> curve(
    Animation<double> parent,
    Curve curve, [
    Curve? back,
  ]) {
    final curved = CurvedAnimation(
      parent: parent,
      curve: curve,
      reverseCurve: back,
    );
    _owned.add(curved);
    return curved;
  }

  void releaseCurves() {
    for (final c in _owned) {
      c.dispose();
    }
    _owned.clear();
  }

  @override
  void dispose() {
    releaseCurves();
    super.dispose();
  }
}

/// A full-screen dialog: slides up from the bottom edge.
class _SlideUpMotion extends StatefulWidget {
  const _SlideUpMotion({
    required this.animation,
    required this.cupertino,
    required this.child,
  });

  final Animation<double> animation;
  final bool cupertino;
  final Widget child;

  @override
  State<_SlideUpMotion> createState() => _SlideUpMotionState();
}

class _SlideUpMotionState extends State<_SlideUpMotion>
    with _Curves<_SlideUpMotion> {
  late Animation<double> _position;

  void _make() {
    releaseCurves();
    final animation = widget.cupertino
        ? curve(
            widget.animation,
            Curves.linearToEaseOut,
            Curves.linearToEaseOut.flipped,
          )
        : curve(widget.animation, Curves.fastOutSlowIn);
    _position = animation;
  }

  @override
  void initState() {
    super.initState();
    _make();
  }

  @override
  void didUpdateWidget(_SlideUpMotion old) {
    super.didUpdateWidget(old);
    if (old.animation != widget.animation ||
        old.cupertino != widget.cupertino) {
      _make();
    }
  }

  @override
  Widget build(BuildContext context) =>
      _Slide(enter: _position, child: widget.child);
}

/// iOS: the page slides in from the trailing edge over the page below,
/// which moves a third of the way out; an edge swipe takes it back.
class _CupertinoMotion extends StatefulWidget {
  const _CupertinoMotion({
    required this.route,
    required this.animation,
    required this.secondary,
    required this.linear,
    required this.child,
  });

  final _PlatformRoute route;
  final Animation<double> animation;
  final Animation<double> secondary;

  /// True while a finger drives the page: no curves.
  final bool linear;
  final Widget child;

  @override
  State<_CupertinoMotion> createState() => _CupertinoMotionState();
}

class _CupertinoMotionState extends State<_CupertinoMotion>
    with _Curves<_CupertinoMotion> {
  late Animation<double> _primary;
  late Animation<double> _secondary;

  void _make() {
    releaseCurves();
    const c = Curves.fastEaseInToSlowEaseOut;
    _primary = curve(widget.animation, c, c.flipped);
    _secondary = curve(widget.secondary, c, c.flipped);
  }

  @override
  void initState() {
    super.initState();
    _make();
  }

  @override
  void didUpdateWidget(_CupertinoMotion old) {
    super.didUpdateWidget(old);
    if (old.animation != widget.animation ||
        old.secondary != widget.secondary) {
      _make();
    }
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    final primary = widget.linear ? widget.animation : _primary;
    final secondary = widget.linear ? widget.secondary : _secondary;
    return _Slide(
      enter: primary,
      from: const Offset(1, 0),
      under: secondary,
      to: const Offset(-1 / 3, 0),
      direction: direction,
      child: CustomPaint(
        painter: _EdgeShadow(primary, direction),
        child: _BackSwipe(route: widget.route, child: widget.child),
      ),
    );
  }
}

/// The soft shadow on the leading edge of an iOS page while it moves.
class _EdgeShadow extends CustomPainter {
  _EdgeShadow(this.animation, this.direction) : super(repaint: animation);

  final Animation<double> animation;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t <= 0 || t >= 1) return;
    final width = size.width * 0.05;
    final rtl = direction == TextDirection.rtl;
    final rect = rtl
        ? Rect.fromLTWH(size.width, 0, width, size.height)
        : Rect.fromLTWH(-width, 0, width, size.height);
    final strength = 1 - t;
    final gradient = LinearGradient(
      begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
      end: rtl ? Alignment.centerLeft : Alignment.centerRight,
      colors: [
        const Color(0x00000000),
        Color.fromRGBO(0, 0, 0, 0.016 * strength),
        Color.fromRGBO(0, 0, 0, 0.07 * strength),
        Color.fromRGBO(0, 0, 0, 0.22 * strength),
      ],
      stops: const [0.0, 0.3, 0.6, 1.0],
    );
    canvas.drawRect(rect, Paint()..shader = gradient.createShader(rect));
  }

  @override
  bool shouldRepaint(_EdgeShadow old) =>
      old.animation != animation || old.direction != direction;
}

/// The iOS back swipe: a drag that starts on the leading edge of a page
/// pops it, unless the page can't be popped (first page, `PopScope`).
class _BackSwipe extends StatefulWidget {
  const _BackSwipe({required this.route, required this.child});

  final _PlatformRoute route;
  final Widget child;

  @override
  State<_BackSwipe> createState() => _BackSwipeState();
}

class _BackSwipeState extends State<_BackSwipe> {
  /// How far from the edge a back swipe may start.
  static const edgeWidth = 20.0;

  late final HorizontalDragGestureRecognizer _drag;
  bool _active = false;

  @override
  void initState() {
    super.initState();
    _drag = HorizontalDragGestureRecognizer(debugOwner: this)
      ..onStart = _start
      ..onUpdate = _update
      ..onEnd = _end
      ..onCancel = _cancel;
  }

  @override
  void dispose() {
    _drag.dispose();
    if (_active) {
      _active = false;
      // The page left mid-swipe: let the navigator settle.
      final route = widget.route;
      if (route.isActive) {
        route._swipeEnd(0);
      } else {
        route.navigator?.didStopUserGesture();
      }
    }
    super.dispose();
  }

  double get _sign =>
      Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;

  double get _width => context.size?.width ?? 1;

  void _down(PointerDownEvent event) {
    if (widget.route.popGestureEnabled) _drag.addPointer(event);
  }

  void _start(DragStartDetails details) {
    _active = true;
    widget.route._swipeStart();
  }

  void _update(DragUpdateDetails details) {
    if (!_active) return;
    widget.route._swipeUpdate(_sign * details.primaryDelta! / _width);
  }

  void _end(DragEndDetails details) {
    if (!_active) return;
    _active = false;
    widget.route._swipeEnd(
      _sign * details.velocity.pixelsPerSecond.dx / _width,
    );
  }

  void _cancel() {
    if (!_active) return;
    _active = false;
    widget.route._swipeEnd(0);
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final inset = Directionality.of(context) == TextDirection.rtl
        ? padding.right
        : padding.left;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        PositionedDirectional(
          start: 0,
          width: math.max(inset, edgeWidth),
          top: 0,
          bottom: 0,
          child: Listener(
            onPointerDown: _down,
            behavior: HitTestBehavior.translucent,
          ),
        ),
      ],
    );
  }
}

/// Android: the new page fades in sliding from the right while the page
/// below fades out to the left; the predictive back gesture (Android 14+)
/// shrinks and drags the page under the finger before it goes.
class _AndroidMotion extends StatefulWidget {
  const _AndroidMotion({
    required this.route,
    required this.animation,
    required this.secondary,
    required this.backdrop,
    required this.child,
  });

  final _PlatformRoute route;
  final Animation<double> animation;
  final Animation<double> secondary;
  final Color backdrop;
  final Widget child;

  @override
  State<_AndroidMotion> createState() => _AndroidMotionState();
}

enum _BackPhase { idle, start, update, commit, cancel }

class _AndroidMotionState extends State<_AndroidMotion>
    with WidgetsBindingObserver {
  static final _live = <_AndroidMotionState>{};

  static const _curve = Curves.easeInOutCubicEmphasized;

  // Predictive back.
  static const _minScale = 0.9;
  static const _cornerRadius = 32.0;
  static const _commitInterval = Interval(0.0, 400 / 450, curve: _curve);

  _BackPhase _phase = _BackPhase.idle;
  PredictiveBackEvent? _startEvent;
  PredictiveBackEvent? _event;
  Offset _lastShift = Offset.zero;
  double _lastBounce = 0;

  // The route may reuse this widget across animation ticks, so a user
  // gesture starting or ending (the page below stays still) is listened to.
  ValueListenable<bool>? _gesture;

  void _listenToGesture() {
    final gesture = widget.route.navigator?.userGestureInProgressNotifier;
    if (identical(gesture, _gesture)) return;
    _gesture?.removeListener(_gestureChanged);
    _gesture = gesture?..addListener(_gestureChanged);
  }

  void _gestureChanged() {
    if (!mounted) return;
    setState(() {
      // A gesture that went back or was cancelled has ended: the next one
      // on this navigator (on a page above this one) finds it idle.
      if (!(_gesture?.value ?? false) &&
          (_phase == _BackPhase.commit || _phase == _BackPhase.cancel)) {
        _phase = _BackPhase.idle;
        _event = null;
        _startEvent = null;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _live.add(this);
    WidgetsBinding.instance.addObserver(this);
    _listenToGesture();
  }

  @override
  void didUpdateWidget(_AndroidMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    _listenToGesture();
  }

  @override
  void dispose() {
    _gesture?.removeListener(_gestureChanged);
    _live.remove(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  NavigatorState? get _navigator => widget.route.navigator;

  bool get _candidate =>
      mounted &&
      widget.route.isCurrent &&
      widget.route.popGestureEnabled &&
      TickerMode.valuesOf(context).enabled;

  // True when a page in a navigator inside this page's navigator can take
  // the gesture: back goes to the innermost navigator (FR-66).
  bool get _deeperCandidate {
    final mine = _navigator;
    if (mine == null) return false;
    for (final other in _live) {
      if (identical(other, this) || !other._candidate) continue;
      var n = other._navigator;
      if (identical(n, mine)) continue;
      while (n != null) {
        n = n.context.findAncestorStateOfType<NavigatorState>();
        if (identical(n, mine)) return true;
      }
    }
    return false;
  }

  // True when a dialog or sheet on a navigator around this page's own is
  // open over it: back closes that first (through the router's back).
  bool get _covered {
    final mine = _navigator;
    final nav = context.getInheritedWidgetOfExactType<_NavScope>()?.nav;
    if (mine == null || nav == null) return false;
    for (final route in nav._overlays) {
      final theirs = route.navigator;
      if (theirs == null || identical(theirs, mine) || !route.isCurrent) {
        continue;
      }
      var n = mine.context.findAncestorStateOfType<NavigatorState>();
      while (n != null) {
        if (identical(n, theirs)) return true;
        n = n.context.findAncestorStateOfType<NavigatorState>();
      }
    }
    return false;
  }

  void _set(_BackPhase phase, PredictiveBackEvent? event) {
    if (!mounted) return;
    setState(() {
      _phase = phase;
      _event = event;
      if (phase == _BackPhase.start) _startEvent = event;
      if (event == null) _startEvent = null;
    });
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent ||
        !_candidate ||
        _deeperCandidate ||
        _covered) {
      return false;
    }
    widget.route.handleStartBackGesture(progress: 1 - backEvent.progress);
    _set(_BackPhase.start, backEvent);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    widget.route.handleUpdateBackGestureProgress(
      progress: 1 - backEvent.progress,
    );
    _set(_BackPhase.update, backEvent);
  }

  @override
  void handleCancelBackGesture() {
    _set(_BackPhase.cancel, null);
    widget.route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    _set(_BackPhase.commit, null);
    widget.route.handleCommitBackGesture();
  }

  @override
  Widget build(BuildContext context) {
    final gesture = widget.route.navigator?.userGestureInProgress ?? false;
    if (gesture && _phase != _BackPhase.idle) return _predictive(context);
    // The page below a predictive back gesture stays still.
    return _FadeForwards(
      animation: widget.animation,
      secondary: widget.secondary,
      backdrop: widget.backdrop,
      still: gesture,
      child: widget.child,
    );
  }

  double _yShift(double height) {
    final start = _startEvent?.touchOffset?.dy ?? 0;
    final now = _event?.touchOffset?.dy ?? start;
    final max = height / 20 - 8;
    final raw = now - start;
    final eased =
        Curves.easeOut.transform((raw.abs() / height).clamp(0.0, 1.0)) *
        raw.sign *
        max;
    return eased.clamp(-max, max);
  }

  Widget _predictive(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final corners = MediaQuery.displayCornerRadiiOf(context);
    return AnimatedBuilder(
      animation: widget.animation,
      builder: (context, child) {
        final value = widget.animation.value;
        double bounce;
        Offset shift;
        double opacity;
        if (_phase == _BackPhase.commit) {
          // The route restarted its animation from 1 for the commit.
          final t = _commitInterval.transform(1 - value);
          bounce = _lastBounce * (1 - t);
          shift = Offset.lerp(_lastShift, Offset(size.height * 0.1, 0), t)!;
          opacity = 1 - t;
        } else {
          bounce = 1 - value;
          final edge = _event?.swipeEdge ?? _startEvent?.swipeEdge;
          final x = (size.width / 20 - 8) * (edge == SwipeEdge.right ? -1 : 1);
          shift = _lastShift = Offset(x * bounce, _yShift(size.height));
          _lastBounce = bounce;
          opacity = 1;
        }
        return Transform.scale(
          scale: 1 - (1 - _minScale) * bounce,
          child: Transform.translate(
            offset: shift,
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: ClipRRect(
                borderRadius:
                    corners ?? BorderRadius.circular(_cornerRadius * bounce),
                child: child,
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// The Android fade-forward motion of one page, as one render object: the
/// page slides in from the right while fading in (and back out when it
/// closes), and moves out to the left while a page opens over it, with
/// [backdrop] behind it while that runs.
///
/// It paints what a pair of [DualTransitionBuilder]s of [FadeTransition]s
/// and [SlideTransition]s would, frame for frame, but no widget builds while
/// the animations run: the render object listens to them, repaints its own
/// layer when the page moves and only updates that layer's opacity when it
/// fades.
class _FadeForwards extends SingleChildRenderObjectWidget {
  const _FadeForwards({
    required this.animation,
    required this.secondary,
    required this.backdrop,
    required this.still,
    required super.child,
  });

  /// The route's own animation.
  final Animation<double> animation;

  /// The route's secondary animation: a page opening or closing over it.
  final Animation<double> secondary;

  /// Painted behind the page while [secondary] runs.
  final Color backdrop;

  /// True while a user gesture drives the navigator: no motion at all.
  final bool still;

  @override
  _RenderFadeForwards createRenderObject(BuildContext context) =>
      _RenderFadeForwards(
        animation: animation,
        secondary: secondary,
        backdrop: backdrop,
        still: still,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFadeForwards renderObject,
  ) {
    renderObject
      ..animation = animation
      ..secondary = secondary
      ..backdrop = backdrop
      ..still = still;
  }
}

class _RenderFadeForwards extends RenderProxyBox {
  _RenderFadeForwards({
    required Animation<double> animation,
    required Animation<double> secondary,
    required Color backdrop,
    required bool still,
  }) : _animation = animation,
       _secondary = secondary,
       _backdrop = backdrop,
       _still = still,
       _primaryStatus = animation.status,
       _secondaryStatus = _flip(secondary.status) {
    _compute();
    _isBoundary = _alpha > 0;
  }

  static const _curve = Curves.easeInOutCubicEmphasized;
  static final _enterSlide = Tween(
    begin: 0.25,
    end: 0.0,
  ).chain(CurveTween(curve: _curve));
  static final _exitSlide = Tween(
    begin: 0.0,
    end: 0.25,
  ).chain(CurveTween(curve: _curve));
  static final _underOut = Tween(
    begin: 0.0,
    end: -0.25,
  ).chain(CurveTween(curve: _curve));
  static final _underBack = Tween(
    begin: -0.25,
    end: 0.0,
  ).chain(CurveTween(curve: _curve));
  static final _fadeIn = Tween(
    begin: 0.0,
    end: 1.0,
  ).chain(CurveTween(curve: const Interval(0.0, 0.75)));
  static final _fadeOut = Tween(
    begin: 1.0,
    end: 0.0,
  ).chain(CurveTween(curve: const Interval(0.0, 0.25)));

  Animation<double> _animation;
  set animation(Animation<double> value) {
    if (identical(value, _animation)) return;
    if (attached) _unlisten(_animation, _primaryChanged);
    _animation = value;
    _primaryStatus = _effective(_primaryStatus, value.status);
    if (attached) _listen(value, _primaryChanged);
    _update();
  }

  Animation<double> _secondary;
  set secondary(Animation<double> value) {
    if (identical(value, _secondary)) return;
    if (attached) _unlisten(_secondary, _secondaryChanged);
    _secondary = value;
    _secondaryStatus = _effective(_secondaryStatus, _flip(value.status));
    if (attached) _listen(value, _secondaryChanged);
    _update();
  }

  Color _backdrop;
  set backdrop(Color value) {
    if (value == _backdrop) return;
    _backdrop = value;
    if (_backdropOn) markNeedsPaint();
  }

  bool _still;
  set still(bool value) {
    if (value == _still) return;
    _still = value;
    _update();
  }

  // What DualTransitionBuilder calls the effective status: the direction a
  // running animation started in, kept until it settles.
  AnimationStatus _primaryStatus;
  // The same for the reverse of the secondary animation.
  AnimationStatus _secondaryStatus;

  // What the last paint used.
  int _alpha = 255;
  double _dx = 0;
  int _secondaryAlpha = 255;
  bool _backdropOn = false;
  bool _ignoring = false;
  bool _isBoundary = true;

  final _secondaryLayer = LayerHandle<OpacityLayer>();

  static AnimationStatus _flip(AnimationStatus status) => switch (status) {
    AnimationStatus.forward => AnimationStatus.reverse,
    AnimationStatus.reverse => AnimationStatus.forward,
    AnimationStatus.completed => AnimationStatus.dismissed,
    AnimationStatus.dismissed => AnimationStatus.completed,
  };

  // DualTransitionBuilder's rule: a running animation keeps the direction
  // it started in until it settles.
  static AnimationStatus _effective(
    AnimationStatus last,
    AnimationStatus current,
  ) => switch (current) {
    AnimationStatus.dismissed || AnimationStatus.completed => current,
    AnimationStatus.forward => last == AnimationStatus.reverse ? last : current,
    AnimationStatus.reverse => last == AnimationStatus.forward ? last : current,
  };

  // The values DualTransitionBuilder hands its forward and reverse
  // builders for an animation at [value] in [status].
  static (double, double) _split(AnimationStatus status, double value) =>
      switch (status) {
        AnimationStatus.dismissed || AnimationStatus.forward => (value, 0.0),
        AnimationStatus.reverse ||
        AnimationStatus.completed => (1.0, 1.0 - value),
      };

  void _listen(Animation<double> a, VoidCallback onValue) {
    a.addListener(onValue);
    a.addStatusListener(_statusChanged);
  }

  void _unlisten(Animation<double> a, VoidCallback onValue) {
    a.removeListener(onValue);
    a.removeStatusListener(_statusChanged);
  }

  void _primaryChanged() => _update();

  void _secondaryChanged() => _update();

  void _statusChanged(AnimationStatus _) {
    _primaryStatus = _effective(_primaryStatus, _animation.status);
    _secondaryStatus = _effective(_secondaryStatus, _flip(_secondary.status));
    _update();
  }

  void _compute() {
    if (_still) {
      _alpha = 255;
      _dx = 0;
      _secondaryAlpha = 255;
      _backdropOn = false;
      _ignoring = false;
      return;
    }
    final (f, r) = _split(_primaryStatus, _animation.value);
    final (sf, sr) = _split(_secondaryStatus, 1.0 - _secondary.value);
    _alpha = Color.getAlphaFromOpacity(
      _fadeIn.transform(f) * _fadeOut.transform(r),
    );
    _secondaryAlpha = Color.getAlphaFromOpacity(
      _fadeIn.transform(sf) * _fadeOut.transform(sr),
    );
    _dx =
        _enterSlide.transform(f) +
        _exitSlide.transform(r) +
        _underBack.transform(sf) +
        _underOut.transform(sr);
    _backdropOn = _secondary.isAnimating;
    // The reverse builder's IgnorePointer: the page takes no input while
    // it closes.
    _ignoring =
        (_primaryStatus == AnimationStatus.reverse ||
            _primaryStatus == AnimationStatus.completed) &&
        _animation.status == AnimationStatus.reverse;
  }

  void _update() {
    final alpha = _alpha;
    final dx = _dx;
    final secondaryAlpha = _secondaryAlpha;
    final backdropOn = _backdropOn;
    final ignoring = _ignoring;
    _compute();
    if (alpha != _alpha) {
      final wasBoundary = _isBoundary;
      _isBoundary = _alpha > 0;
      if (child != null && wasBoundary != _isBoundary) {
        markNeedsCompositingBitsUpdate();
      }
      markNeedsCompositedLayerUpdate();
    }
    if (dx != _dx ||
        secondaryAlpha != _secondaryAlpha ||
        backdropOn != _backdropOn) {
      markNeedsPaint();
    }
    if (ignoring != _ignoring ||
        (alpha == 0) != (_alpha == 0) ||
        (secondaryAlpha == 0) != (_secondaryAlpha == 0)) {
      markNeedsSemanticsUpdate();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen(_animation, _primaryChanged);
    _listen(_secondary, _secondaryChanged);
    // In case they changed while nothing listened.
    _statusChanged(_animation.status);
  }

  @override
  void detach() {
    _unlisten(_animation, _primaryChanged);
    _unlisten(_secondary, _secondaryChanged);
    super.detach();
  }

  @override
  void dispose() {
    _secondaryLayer.layer = null;
    super.dispose();
  }

  Offset get _shift => Offset(_dx * size.width, 0);

  @override
  bool get isRepaintBoundary => child != null && _isBoundary;

  @override
  OffsetLayer updateCompositedLayer({
    required covariant OpacityLayer? oldLayer,
  }) => (oldLayer ?? OpacityLayer())..alpha = _alpha;

  @override
  bool paintsChild(RenderBox child) => _alpha > 0 && _secondaryAlpha > 0;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || _alpha == 0) {
      _secondaryLayer.layer = null;
      return;
    }
    final at = offset + Offset(_dx * size.width, 0);
    if (_backdropOn && _backdrop.a > 0) {
      // Behind the page, moving with it: the secondary slide is the
      // page's alone, so the backdrop takes only the primary one.
      final (f, r) = _split(_primaryStatus, _animation.value);
      final primary = _still
          ? 0.0
          : _enterSlide.transform(f) + _exitSlide.transform(r);
      context.canvas.drawRect(
        (offset + Offset(primary * size.width, 0)) & size,
        Paint()..color = _backdrop,
      );
    }
    if (_secondaryAlpha == 0) {
      _secondaryLayer.layer = null;
    } else if (_secondaryAlpha < 255) {
      _secondaryLayer.layer = context.pushOpacity(
        at,
        _secondaryAlpha,
        (context, offset) => context.paintChild(child, offset),
        oldLayer: _secondaryLayer.layer,
      );
    } else {
      _secondaryLayer.layer = null;
      context.paintChild(child, at);
    }
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      !_ignoring && super.hitTest(result, position: position);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _shift,
        position: position,
        hitTest: (result, position) =>
            super.hitTestChildren(result, position: position),
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(_dx * size.width, 0, 0, 1);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    final child = this.child;
    if (child != null && _alpha > 0 && _secondaryAlpha > 0) visitor(child);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config.isBlockingUserActions = _ignoring;
  }
}

/// A page sliding in, and out of the way of the page above it, painted by
/// one render object: [SlideTransition]s' frames without rebuilding.
///
/// It is at `from` (a fraction of its size) when [enter] is 0 and in place
/// at 1, plus `to` times [under]. Only the [enter] move applies to taps,
/// as with a `SlideTransition(transformHitTests: false)` for [under].
class _Slide extends SingleChildRenderObjectWidget {
  const _Slide({
    required this.enter,
    this.from = const Offset(0, 1),
    this.under,
    this.to = Offset.zero,
    this.direction,
    required super.child,
  });

  final Animation<double> enter;
  final Offset from;
  final Animation<double>? under;
  final Offset to;

  /// Right to left mirrors the horizontal moves.
  final TextDirection? direction;

  @override
  _RenderSlide createRenderObject(BuildContext context) => _RenderSlide(
    enter: enter,
    from: from,
    under: under,
    to: to,
    direction: direction,
  );

  @override
  void updateRenderObject(BuildContext context, _RenderSlide renderObject) {
    renderObject
      ..enter = enter
      ..from = from
      ..under = under
      ..to = to
      ..direction = direction;
  }
}

class _RenderSlide extends RenderProxyBox {
  _RenderSlide({
    required Animation<double> enter,
    required Offset from,
    required Animation<double>? under,
    required Offset to,
    required TextDirection? direction,
  }) : _enter = enter,
       _from = from,
       _under = under,
       _to = to,
       _direction = direction;

  Animation<double> _enter;
  set enter(Animation<double> value) {
    if (identical(value, _enter)) return;
    if (attached) _enter.removeListener(markNeedsPaint);
    _enter = value;
    if (attached) _enter.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  Offset _from;
  set from(Offset value) {
    if (value == _from) return;
    _from = value;
    markNeedsPaint();
  }

  Animation<double>? _under;
  set under(Animation<double>? value) {
    if (identical(value, _under)) return;
    if (attached) _under?.removeListener(markNeedsPaint);
    _under = value;
    if (attached) _under?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  Offset _to;
  set to(Offset value) {
    if (value == _to) return;
    _to = value;
    markNeedsPaint();
  }

  TextDirection? _direction;
  set direction(TextDirection? value) {
    if (value == _direction) return;
    _direction = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _enter.addListener(markNeedsPaint);
    _under?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _enter.removeListener(markNeedsPaint);
    _under?.removeListener(markNeedsPaint);
    super.detach();
  }

  Offset _fraction(bool withUnder) {
    var f = _from * (1 - _enter.value);
    final under = _under;
    if (withUnder && under != null) f += _to * under.value;
    if (_direction == TextDirection.rtl) f = Offset(-f.dx, f.dy);
    return f;
  }

  Offset _shift(bool withUnder) {
    final f = _fraction(withUnder);
    return Offset(f.dx * size.width, f.dy * size.height);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child != null) context.paintChild(child, offset + _shift(true));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _shift(false),
        position: position,
        hitTest: (result, position) =>
            super.hitTestChildren(result, position: position),
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final shift = _shift(true);
    transform.translateByDouble(shift.dx, shift.dy, 0, 1);
  }
}

/// The built-in [ScreenTransition]s other than `platform` and `custom`.
enum _Preset {
  fade,
  slide,
  slideUp,
  scale,
  none,
  leftToRight,
  upToDown,
  zoom,
  size,
  circularReveal,
}

/// A built-in transition painted by one render object: the page moves,
/// scales, fades or is revealed on every frame without a widget building.
/// The animation is eased out going in and eased in going out.
class _PresetMotion extends SingleChildRenderObjectWidget {
  const _PresetMotion({
    required this.preset,
    required this.animation,
    required super.child,
  });

  final _Preset preset;
  final Animation<double> animation;

  @override
  _RenderPresetMotion createRenderObject(BuildContext context) =>
      _RenderPresetMotion(preset: preset, animation: animation);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPresetMotion renderObject,
  ) {
    renderObject
      ..preset = preset
      ..animation = animation;
  }
}

class _RenderPresetMotion extends RenderProxyBox {
  _RenderPresetMotion({
    required _Preset preset,
    required Animation<double> animation,
  }) : _preset = preset,
       _animation = animation,
       _curved = _curve(animation) {
    _alpha = _computeAlpha();
  }

  static CurvedAnimation _curve(Animation<double> parent) => CurvedAnimation(
    parent: parent,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  _Preset _preset;
  set preset(_Preset value) {
    if (value == _preset) return;
    final wasBoundary = isRepaintBoundary;
    _preset = value;
    _alpha = _computeAlpha();
    if (wasBoundary != isRepaintBoundary) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  Animation<double> _animation;
  CurvedAnimation _curved;
  set animation(Animation<double> value) {
    if (identical(value, _animation)) return;
    if (attached) _curved.removeListener(_changed);
    _curved.dispose();
    _animation = value;
    _curved = _curve(value);
    if (attached) _curved.addListener(_changed);
    _changed();
  }

  int _alpha = 255;
  final _transformLayer = LayerHandle<TransformLayer>();
  final _clipRectLayer = LayerHandle<ClipRectLayer>();
  final _clipPathLayer = LayerHandle<ClipPathLayer>();

  bool get _fades => _preset == _Preset.fade || _preset == _Preset.scale;

  int _computeAlpha() =>
      _fades ? Color.getAlphaFromOpacity(_curved.value) : 255;

  void _changed() {
    final alpha = _computeAlpha();
    if (alpha != _alpha) {
      final wasBoundary = isRepaintBoundary;
      final wasZero = _alpha == 0;
      _alpha = alpha;
      if (wasBoundary != isRepaintBoundary) markNeedsCompositingBitsUpdate();
      markNeedsCompositedLayerUpdate();
      if (wasZero != (alpha == 0)) markNeedsSemanticsUpdate();
    }
    if (_preset != _Preset.fade) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _curved.addListener(_changed);
    _changed();
  }

  @override
  void detach() {
    _curved.removeListener(_changed);
    super.detach();
  }

  @override
  void dispose() {
    _curved.dispose();
    _transformLayer.layer = null;
    _clipRectLayer.layer = null;
    _clipPathLayer.layer = null;
    super.dispose();
  }

  // Fading presets fade on their own layer, so a fading frame only
  // changes that layer's opacity, as FadeTransition does.
  @override
  bool get isRepaintBoundary => child != null && _fades && _alpha > 0;

  @override
  OffsetLayer updateCompositedLayer({
    required covariant OffsetLayer? oldLayer,
  }) {
    if (!_fades) return super.updateCompositedLayer(oldLayer: oldLayer);
    return ((oldLayer is OpacityLayer ? oldLayer : null) ?? OpacityLayer())
      ..alpha = _alpha;
  }

  /// Where the page is, as a fraction of its size, for the sliding ones.
  Offset get _slide {
    final left = 1 - _curved.value;
    return switch (_preset) {
      _Preset.slide => Offset(left, 0),
      _Preset.slideUp => Offset(0, left),
      _Preset.leftToRight => Offset(-left, 0),
      _Preset.upToDown => Offset(0, -left),
      _ => Offset.zero,
    };
  }

  /// The scale, for the zooming ones; null when it does not scale.
  double? get _scale => switch (_preset) {
    _Preset.scale => 0.9 + 0.1 * _curved.value,
    _Preset.zoom => _curved.value,
    _ => null,
  };

  Matrix4 _scaling(double scale) {
    final center = size.center(Offset.zero);
    return Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-center.dx, -center.dy, 0, 1);
  }

  /// The part shown, for the revealing ones; null when all of it shows.
  Rect? get _revealRect {
    final t = _curved.value;
    if (_preset != _Preset.size || t >= 1) return null;
    final h = size.height * t;
    return Rect.fromLTWH(0, (size.height - h) / 2, size.width, h);
  }

  double? get _revealRadius {
    final t = _curved.value;
    if (_preset != _Preset.circularReveal || t >= 1) return null;
    return t * (size.center(Offset.zero).distance);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || _alpha == 0) return;
    void paintChild(PaintingContext context, Offset at) =>
        context.paintChild(child, at);
    final scale = _scale;
    if (scale != null && scale != 1) {
      if (scale <= 0) return;
      _transformLayer.layer = context.pushTransform(
        needsCompositing,
        offset,
        _scaling(scale),
        paintChild,
        oldLayer: _transformLayer.layer,
      );
      return;
    }
    _transformLayer.layer = null;
    final rect = _revealRect;
    if (rect != null) {
      _clipRectLayer.layer = context.pushClipRect(
        needsCompositing,
        offset,
        rect,
        paintChild,
        oldLayer: _clipRectLayer.layer,
      );
      return;
    }
    _clipRectLayer.layer = null;
    final radius = _revealRadius;
    if (radius != null) {
      final circle = Rect.fromCircle(
        center: size.center(Offset.zero),
        radius: radius,
      );
      _clipPathLayer.layer = context.pushClipPath(
        needsCompositing,
        offset,
        circle,
        Path()..addOval(circle),
        paintChild,
        clipBehavior: Clip.antiAlias,
        oldLayer: _clipPathLayer.layer,
      );
      return;
    }
    _clipPathLayer.layer = null;
    final slide = _slide;
    context.paintChild(
      child,
      offset + Offset(slide.dx * size.width, slide.dy * size.height),
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final scale = _scale;
    if (scale != null) {
      if (scale <= 0) return false;
      return result.addWithPaintTransform(
        transform: _scaling(scale),
        position: position,
        hitTest: (result, position) =>
            super.hitTestChildren(result, position: position),
      );
    }
    final rect = _revealRect;
    if (rect != null && !rect.contains(position)) return false;
    final radius = _revealRadius;
    if (radius != null &&
        (position - size.center(Offset.zero)).distance > radius) {
      return false;
    }
    final slide = _slide;
    return result.addWithPaintOffset(
      offset: Offset(slide.dx * size.width, slide.dy * size.height),
      position: position,
      hitTest: (result, position) =>
          super.hitTestChildren(result, position: position),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final scale = _scale;
    if (scale != null) {
      transform.multiply(_scaling(scale));
      return;
    }
    final slide = _slide;
    transform.translateByDouble(
      slide.dx * size.width,
      slide.dy * size.height,
      0,
      1,
    );
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    final child = this.child;
    if (child != null && _alpha > 0) visitor(child);
  }
}

/// Windows, Linux and Fuchsia: the new page zooms in from slightly smaller
/// while the page below zooms slightly larger.
class _ZoomMotion extends StatelessWidget {
  const _ZoomMotion({
    required this.animation,
    required this.secondary,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondary;
  final Widget child;

  // Close to Android's "fast out extra slow in".
  static final _sequence = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: 0.4,
      ).chain(CurveTween(curve: const Cubic(0.05, 0.0, 0.133333, 0.06))),
      weight: 0.166666,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.4,
        end: 1.0,
      ).chain(CurveTween(curve: const Cubic(0.208333, 0.82, 0.25, 1.0))),
      weight: 1.0 - 0.166666,
    ),
  ]);
  static final _enterFade = Tween(
    begin: 0.0,
    end: 1.0,
  ).chain(CurveTween(curve: const Interval(0.125, 0.250)));
  static final _enterScale = Tween(begin: 0.85, end: 1.0).chain(_sequence);
  static final _returnScale = Tween(begin: 1.10, end: 1.0).chain(_sequence);
  static final _scrim = Tween(
    begin: 0.0,
    end: 0.60,
  ).chain(CurveTween(curve: const Interval(0.2075, 0.4175)));
  static final _exitFade = Tween(
    begin: 1.0,
    end: 0.0,
  ).chain(CurveTween(curve: const Interval(0.0825, 0.2075)));
  static final _exitScale = Tween(begin: 1.0, end: 1.05).chain(_sequence);
  static final _leaveScale = Tween(begin: 1.0, end: 0.90).chain(_sequence);

  static Widget _enter(
    Animation<double> a,
    Widget? child, {
    bool back = false,
  }) {
    return AnimatedBuilder(
      animation: a,
      builder: (context, child) => ColoredBox(
        color: Color.fromRGBO(
          0,
          0,
          0,
          !back && !a.isCompleted ? _scrim.evaluate(a) : 0,
        ),
        child: child,
      ),
      child: FadeTransition(
        opacity: back ? kAlwaysCompleteAnimation : _enterFade.animate(a),
        child: ScaleTransition(
          scale: (back ? _returnScale : _enterScale).animate(a),
          filterQuality: FilterQuality.medium,
          child: child,
        ),
      ),
    );
  }

  static Widget _exit(Animation<double> a, Widget? child, {bool back = false}) {
    return FadeTransition(
      opacity: back ? _exitFade.animate(a) : kAlwaysCompleteAnimation,
      child: ScaleTransition(
        scale: (back ? _leaveScale : _exitScale).animate(a),
        filterQuality: FilterQuality.medium,
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DualTransitionBuilder(
    animation: animation,
    forwardBuilder: (context, a, child) => _enter(a, child),
    reverseBuilder: (context, a, child) => _exit(a, child, back: true),
    child: DualTransitionBuilder(
      animation: ReverseAnimation(secondary),
      forwardBuilder: (context, a, child) => _enter(a, child, back: true),
      reverseBuilder: (context, a, child) => _exit(a, child),
      child: child,
    ),
  );
}

// ---------------------------------------------------------------- dialog

/// A dialog over the current screen: fades in over a barrier that closes
/// it when tapped (unless [barrierDismissible] is false).
final class _DialogRoute<T> extends RawDialogRoute<T> with _LuciaRoute<T> {
  _DialogRoute({
    required WidgetBuilder builder,
    required NavStyle style,
    super.settings,
    super.barrierDismissible,
  }) : super(
         pageBuilder: (context, _, _) => Semantics(
           hitTestBehavior: SemanticsHitTestBehavior.opaque,
           child: SafeArea(child: Builder(builder: builder)),
         ),
         barrierColor: style.barrier,
         barrierLabel: 'Dismiss',
         transitionDuration: const Duration(milliseconds: 150),
         transitionBuilder: _fade,
       );

  static final _easeOut = CurveTween(curve: Curves.easeOut);

  static Widget _fade(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondary,
    Widget child,
  ) => FadeTransition(opacity: animation.drive(_easeOut), child: child);
}

// ----------------------------------------------------------------- sheet

/// A modal bottom sheet: slides up from the bottom, as tall as its content
/// (up to the screen), closed by the barrier or by dragging it down.
final class _SheetRoute<T> extends PopupRoute<T> with _LuciaRoute<T> {
  _SheetRoute({required this.builder, required this.style, super.settings});

  final WidgetBuilder builder;
  final NavStyle style;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 250);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 200);

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Dismiss';

  @override
  Color? get barrierColor => style.barrier;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    hitTestBehavior: SemanticsHitTestBehavior.opaque,
    child: DisplayFeatureSubScreen(
      child: Builder(
        builder: (context) => MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: _Sheet(route: this),
        ),
      ),
    ),
  );

  // Dragging moves the route's own animation, as the platform sheets do.
  void _drag(double fraction) {
    if (isCurrent) controller!.value -= fraction;
  }

  /// [velocity] in logical pixels per second, down is positive.
  void _release(double velocity, double height) {
    final controller = this.controller!;
    if (velocity > 700) {
      final fling = -velocity / height;
      if (controller.value > 0) controller.fling(velocity: fling);
      if (fling < 0 && isCurrent) navigator!.pop();
    } else if (controller.value < 0.5) {
      if (controller.value > 0) controller.fling(velocity: -1);
      if (isCurrent) navigator!.pop();
    } else {
      controller.forward();
    }
  }
}

class _Sheet extends StatefulWidget {
  const _Sheet({required this.route});

  final _SheetRoute<Object?> route;

  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  static const _decelerate = Cubic(0.0, 0.0, 0.2, 1.0);

  final _content = GlobalKey(debugLabel: 'lucia sheet');
  final _animation = ProxyAnimation();
  CurvedAnimation? _curved;

  @override
  void initState() {
    super.initState();
    _animation.parent = _curve(_decelerate);
  }

  CurvedAnimation _curve(Curve curve) {
    _curved?.dispose();
    return _curved = CurvedAnimation(
      parent: widget.route.animation!,
      curve: curve,
      reverseCurve: curve,
    );
  }

  @override
  void dispose() {
    _curved?.dispose();
    super.dispose();
  }

  double get _height =>
      (_content.currentContext?.findRenderObject() as RenderBox?)
          ?.size
          .height ??
      1;

  void _start(DragStartDetails _) {
    // Follow the finger one to one while dragging.
    _curved?.dispose();
    _curved = null;
    _animation.parent = widget.route.animation;
  }

  void _update(DragUpdateDetails details) =>
      widget.route._drag(details.primaryDelta! / _height);

  void _end(DragEndDetails details) {
    final from = widget.route.animation!.value;
    // Continue from where the finger left it without a jump.
    _animation.parent = _curve(Split(from, endCurve: _decelerate));
    widget.route._release(details.velocity.pixelsPerSecond.dy, _height);
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final style = route.style;
    final radius = Radius.circular(style.sheetRadius);
    final content = DefaultTextStyle(
      style: style._text(context, style._onSurface(context)),
      child: Builder(builder: route.builder),
    );
    final framed =
        style.sheetFrame?.call(context, content) ??
        DecoratedBox(
          decoration: BoxDecoration(
            color: style._surface(context),
            borderRadius: BorderRadius.vertical(top: radius),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.vertical(top: radius),
            child: content,
          ),
        );
    return CustomSingleChildLayout(
      delegate: _SheetLayout(_animation, style.sheetMaxWidth),
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        label: 'Bottom sheet',
        explicitChildNodes: true,
        child: Semantics(
          container: true,
          onDismiss: () {
            if (route.isCurrent) route.navigator!.pop();
          },
          child: GestureDetector(
            excludeFromSemantics: true,
            onVerticalDragStart: _start,
            onVerticalDragUpdate: _update,
            onVerticalDragEnd: _end,
            child: KeyedSubtree(key: _content, child: framed),
          ),
        ),
      ),
    );
  }
}

/// Full width up to [maxWidth], centred, as tall as its content up to the
/// screen, and [progress] of its height up from the bottom edge.
class _SheetLayout extends SingleChildLayoutDelegate {
  _SheetLayout(this.progress, this.maxWidth) : super(relayout: progress);

  final Animation<double> progress;
  final double maxWidth;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(maxWidth, constraints.maxWidth);
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: constraints.maxHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    (size.width - childSize.width) / 2,
    size.height - childSize.height * progress.value,
  );

  @override
  bool shouldRelayout(_SheetLayout old) =>
      old.progress != progress || old.maxWidth != maxWidth;
}

// ------------------------------------------------------------ snack bars

/// A snack bar for `nav.snack`: a short message at the bottom of the
/// screen, over every screen, that hides itself after [duration].
///
/// ```dart
/// nav.snack(
///   Snack(
///     const Text('Deleted'),
///     action: SnackAction(label: 'Undo', onPressed: () {}),
///   ),
/// );
/// ```
@immutable
final class Snack {
  /// A snack bar showing [content].
  const Snack(
    this.content, {
    this.duration = const Duration(milliseconds: 4000),
    this.action,
    this.background,
    this.foreground,
  });

  /// The message, usually a `Text`.
  final Widget content;

  /// How long it stays. With an action and a screen reader on, it stays
  /// until it is acted on or swiped away.
  final Duration duration;

  /// An optional button; pressing it also hides the snack bar.
  final SnackAction? action;

  /// Background; [NavStyle.snackBackground] when null.
  final Color? background;

  /// Text colour; [NavStyle.snackForeground] when null.
  final Color? foreground;
}

/// The button of a [Snack].
@immutable
final class SnackAction {
  /// A button labelled [label] that calls [onPressed].
  const SnackAction({required this.label, required this.onPressed});

  /// The button's text.
  final String label;

  /// Called when it is pressed.
  final VoidCallback onPressed;
}

/// One snack bar on screen; [onGone] runs once it has left.
class _SnackView extends StatefulWidget {
  const _SnackView({
    required this.snack,
    required this.style,
    required this.onGone,
    required this.hide,
  });

  final Snack snack;
  final NavStyle style;
  final VoidCallback onGone;

  /// Hides this snack bar when it notifies.
  final Listenable hide;

  @override
  State<_SnackView> createState() => _SnackViewState();
}

class _SnackViewState extends State<_SnackView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  late final CurvedAnimation _height = CurvedAnimation(
    parent: _controller,
    curve: Curves.fastOutSlowIn,
  );
  late final CurvedAnimation _fade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.4, 1.0),
  );
  Timer? _timer;
  bool _leaving = false;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    widget.hide.addListener(_hide);
    _controller.forward().whenComplete(_wait);
  }

  void _wait() {
    if (!mounted || _leaving) return;
    final stays =
        widget.snack.action != null &&
        (MediaQuery.maybeAccessibleNavigationOf(context) ?? false);
    if (!stays) _timer = Timer(widget.snack.duration, _hide);
  }

  void _hide() {
    if (_leaving || !mounted) return;
    _leaving = true;
    _timer?.cancel();
    _controller.reverse().whenComplete(_finish);
  }

  void _finish() {
    if (_gone) return;
    _gone = true;
    widget.onGone();
  }

  @override
  void dispose() {
    widget.hide.removeListener(_hide);
    _timer?.cancel();
    _height.dispose();
    _fade.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snack = widget.snack;
    final style = widget.style;
    final foreground = snack.foreground ?? style._snackForeground(context);
    final action = snack.action;
    final bar = ColoredBox(
      color: snack.background ?? style._snackBackground(context),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: DefaultTextStyle(
                    style: style._text(context, foreground),
                    child: snack.content,
                  ),
                ),
              ),
              if (action != null)
                Semantics(
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      action.onPressed();
                      _hide();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                      child: Text(
                        action.label,
                        style: style
                            ._text(context, style._snackAction(context))
                            .copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return ValueListenableBuilder<double>(
      valueListenable: _SnackClearance.of(Overlay.of(context)).inset,
      builder: (context, inset, child) => Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: inset > 0
            ? MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: child!,
              )
            : child,
      ),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Semantics(
          container: true,
          liveRegion: true,
          onDismiss: _hide,
          child: Dismissible(
            key: ObjectKey(snack),
            direction: DismissDirection.down,
            onDismissed: (_) {
              _leaving = true;
              _timer?.cancel();
              _finish();
            },
            child: ClipRect(
              child: AnimatedBuilder(
                animation: _height,
                builder: (context, child) => Align(
                  alignment: Alignment.topCenter,
                  heightFactor: _height.value,
                  child: child,
                ),
                child: FadeTransition(opacity: _fade, child: bar),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps snack bars from `nav.snack` clear of [child]: while [child] is
/// on the current screen, snack bars show above it rather than over it.
///
/// Wrap your own bottom bar in it, so a snack bar never covers the tabs:
///
/// ```dart
/// SnackClear(child: MyTabBar(...))
/// ```
class SnackClear extends SingleChildRenderObjectWidget {
  /// Keeps snack bars clear of [child].
  const SnackClear({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSnackClear(_clearance(context), _current(context));

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderSnackClear renderObject,
  ) {
    renderObject
      ..clearance = _clearance(context)
      ..current = _current(context);
  }

  static _SnackClearance _clearance(BuildContext context) =>
      _SnackClearance.of(Overlay.of(context, rootOverlay: true));

  // Rebuilds when the route stops or starts being the top one.
  static bool _current(BuildContext context) =>
      ModalRoute.of(context)?.isCurrent ?? true;
}

class _RenderSnackClear extends RenderProxyBox {
  _RenderSnackClear(this._clearance, this._current);

  _SnackClearance _clearance;
  set clearance(_SnackClearance value) {
    if (identical(value, _clearance)) return;
    _clearance.remove(this);
    _clearance = value;
    _measureSoon();
  }

  bool _current;
  set current(bool value) {
    if (value == _current) return;
    _current = value;
    _measureSoon();
  }

  bool _scheduled = false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _measureSoon();
  }

  @override
  void detach() {
    _clearance.remove(this);
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _measureSoon();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    _measureSoon();
  }

  void _measureSoon() {
    if (_scheduled) return;
    _scheduled = true;
    final binding = SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _scheduled = false;
        _measure();
      }, debugLabel: 'SnackClear');
    // Asked during a frame (layout, paint, a build), the callback runs at
    // the end of that frame: asking for another frame would only add one.
    if (binding.schedulerPhase == SchedulerPhase.idle) {
      binding.ensureVisualUpdate();
    }
  }

  void _measure() {
    if (!attached || !hasSize || !_current) {
      _clearance.remove(this);
      return;
    }
    final screen = _clearance.overlay.context.findRenderObject();
    if (screen is! RenderBox || !screen.hasSize) {
      _clearance.remove(this);
      return;
    }
    final top = localToGlobal(Offset.zero, ancestor: screen).dy;
    _clearance.set(
      this,
      (screen.size.height - top).clamp(0, screen.size.height),
    );
  }
}

/// How far snack bars of one overlay keep up from the bottom.
final class _SnackClearance {
  _SnackClearance._(this.overlay);

  static final _all = Expando<_SnackClearance>('SnackClearance');

  static _SnackClearance of(OverlayState overlay) =>
      _all[overlay] ??= _SnackClearance._(overlay);

  final OverlayState overlay;
  final inset = ValueNotifier<double>(0);
  final _boxes = <RenderObject, double>{};

  void set(RenderObject box, double value) {
    _boxes[box] = value;
    _update();
  }

  void remove(RenderObject box) {
    if (_boxes.remove(box) != null) _update();
  }

  bool _scheduled = false;

  void _update() {
    // A bar can leave mid-build; snack bars move after that frame.
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      if (_scheduled) return;
      _scheduled = true;
      // Runs at the end of this frame: no other frame needed.
      binding.addPostFrameCallback((_) {
        _scheduled = false;
        _update();
      }, debugLabel: 'SnackClearance');
      return;
    }
    var most = 0.0;
    for (final v in _boxes.values) {
      if (v > most) most = v;
    }
    inset.value = most;
  }
}

/// The snack bars of one [Nav]: one at a time, in order.
final class _Snacks {
  final _queue = <Snack>[];
  final _hide = ValueNotifier<int>(0);
  OverlayEntry? _entry;

  void show(Snack snack, OverlayState overlay, NavStyle style) {
    _queue.add(snack);
    if (_entry == null) _next(overlay, style);
  }

  void _next(OverlayState overlay, NavStyle style) {
    if (_queue.isEmpty || !overlay.mounted) {
      _queue.clear();
      return;
    }
    final snack = _queue.removeAt(0);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _SnackView(
        snack: snack,
        style: style,
        hide: _hide,
        onGone: () {
          if (!identical(_entry, entry)) return;
          _entry = null;
          entry
            ..remove()
            ..dispose();
          _next(overlay, style);
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  void hide() => _hide.value++;

  bool get isOpen => _entry != null || _queue.isNotEmpty;

  /// Hides the snack bar on screen and drops the ones waiting.
  void clear() {
    _queue.clear();
    if (_entry != null) hide();
  }

  void dispose() {
    _queue.clear();
    final entry = _entry;
    _entry = null;
    entry
      ?..remove()
      ..dispose();
    _hide.dispose();
  }
}

// -------------------------------------------------------------- not found

/// The default page for an unknown location: a title bar (with a back
/// button when there is a screen to go back to) and the missing path.
class _NotFoundPage extends StatelessWidget {
  const _NotFoundPage(this.uri);
  final Uri uri;

  @override
  Widget build(BuildContext context) {
    final style = _styleOf(context);
    final color = style._onSurface(context);
    final text = style._text(context, color);
    final canBack = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    return ColoredBox(
      color: style._surface(context),
      child: DefaultTextStyle(
        style: text,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 64,
                child: Row(
                  children: [
                    if (canBack) _BackButton(color: color),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(
                          start: canBack ? 4 : 16,
                          end: 16,
                        ),
                        child: Semantics(
                          header: true,
                          child: Text(
                            'Page not found',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.copyWith(fontSize: 22, height: 1.27),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Nothing at ${uri.path}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Back',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.maybePop(context),
      child: SizedBox.square(
        dimension: 48,
        child: Center(
          child: CustomPaint(
            size: const Size.square(24),
            painter: _ArrowPainter(color, Directionality.of(context)),
          ),
        ),
      ),
    ),
  );
}

/// A back arrow pointing to the leading edge.
class _ArrowPainter extends CustomPainter {
  _ArrowPainter(this.color, this.direction);
  final Color color;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    if (direction == TextDirection.rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final s = size.width / 24;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..drawLine(Offset(5 * s, 12 * s), Offset(19 * s, 12 * s), paint)
      ..drawPath(
        Path()
          ..moveTo(11 * s, 6 * s)
          ..lineTo(5 * s, 12 * s)
          ..lineTo(11 * s, 18 * s),
        paint,
      );
  }

  @override
  bool shouldRepaint(_ArrowPainter old) =>
      old.color != color || old.direction != direction;
}
