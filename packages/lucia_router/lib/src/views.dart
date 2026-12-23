part of 'router.dart';

extension _Views on Nav {
  Widget _buildRoot(BuildContext context) {
    if (_root.nodes.isEmpty) return loading ?? const SizedBox.shrink();
    // The same widget every time: the router's own rebuilds stop here, and
    // only the navigators whose screens changed rebuild (they listen).
    return _rootView ??= _BackSignal(
      child: _NavScope(
        nav: this,
        child: _StackView(nav: this, stack: _root),
      ),
    );
  }

  List<Page<Object?>> _pagesFor(_Stack stack) {
    final used = <String>{};
    return [for (final node in stack.nodes) _pageIn(node, used)];
  }

  /// [node]'s page, made once. Each page gets a restoration id unique in
  /// its navigator and the same after a restart (the location and how many
  /// pages below have it), so `Restore` and `RestoreStores` in a screen
  /// get their data back.
  Page<Object?> _pageIn(_Node node, Set<String> used) {
    final page = node.page;
    if (page != null) {
      final id = page.restorationId;
      if (id == null || used.add(id)) return page;
    }
    final base = switch (node) {
      _PageNode() => node.uri.toString(),
      _ShellNode() => '(shell)',
      _TabsNode() => '(tabs)',
      _RootMarker() => throw StateError('unreachable'),
    };
    var n = 0;
    while (!used.add('$base#$n')) {
      n++;
    }
    return node.page = _pageFor(node, '$base#$n');
  }

  Page<Object?> _pageFor(_Node node, String restorationId) {
    switch (node) {
      case _PageNode():
        final c = node.c;
        final error = node.error;
        Widget child = c != null
            ? c.screen._build(node.args)
            : error != null && errorPage != null
            ? errorPage!(node.uri, error)
            : notFound(node.uri);
        final leave = c?.screen.leave;
        if (leave != null) child = LeaveGuard(check: leave, child: child);
        child = _PageInfo(node: node, child: child);
        final stores = node.ownsStores ? node.link : node.below;
        if (stores != null) child = Scope.linked(link: stores, child: child);
        final screen = c?.screen;
        if (screen?.onBuilt case final built?) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!node.left) _hook(built, node, 'onBuilt');
          });
        }
        final custom = screen?.pageBuilder;
        if (custom != null) {
          final page = custom(NavState._(node), child);
          if (page.key != ObjectKey(node)) {
            throw ArgumentError(
              'Lucia Nav: the pageBuilder of ${screen!.path} must give its '
              'page key: state.pageKey.',
            );
          }
          return page;
        }
        return _NavPage(
          key: ObjectKey(node),
          name: node.uri.toString(),
          restorationId: restorationId,
          node: node,
          kind: screen?.kind ?? ScreenKind.page,
          transition: screen?.transition ?? transition,
          duration: screen?.duration,
          style: style,
          screen: screen,
          child: child,
        );
      case _ShellNode():
        return _NavPage(
          key: ObjectKey(node),
          restorationId: restorationId,
          node: node,
          kind: ScreenKind.page,
          transition: transition,
          style: style,
          child: _ShellView(nav: this, node: node),
        );
      case _TabsNode():
        return _NavPage(
          key: ObjectKey(node),
          restorationId: restorationId,
          node: node,
          kind: ScreenKind.page,
          transition: transition,
          style: style,
          child: _TabsNodeView(nav: this, node: node),
        );
      case _RootMarker():
        throw StateError('unreachable');
    }
  }
}

/// Rebuilds its navigator when the router changes.
class _StackView extends StatefulWidget {
  const _StackView({required this.nav, required this.stack});

  final Nav nav;
  final _Stack stack;

  @override
  State<_StackView> createState() => _StackViewState();
}

class _StackViewState extends State<_StackView> {
  // What the last build showed: a navigator rebuilds only when its own
  // screens change, because a rebuild tells every route in it to update.
  List<_Node> _nodes = const [];
  List<_PageNode> _owners = const [];
  GlobalKey<NavigatorState>? _key;

  @override
  void initState() {
    super.initState();
    widget.nav._delegate.addListener(_changed);
  }

  @override
  void didUpdateWidget(_StackView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.nav, widget.nav)) {
      oldWidget.nav._delegate.removeListener(_changed);
      widget.nav._delegate.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.nav._delegate.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final stack = widget.stack;
    if (_same(_nodes, stack.nodes) &&
        _same(_owners, stack.owners) &&
        identical(_key, stack.key)) {
      return;
    }
    if (identical(_key, stack.key)) _pagesOnly(stack.key.currentState);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final stack = widget.stack;
    _nodes = List.of(stack.nodes);
    _owners = List.of(stack.owners);
    // An app-given key just taken over from a shell or tabs that left: the
    // navigator state comes along with the key, so its old pages go and
    // the new ones arrive at once, as in a new navigator.
    final claimed = !identical(_key, stack.key) && stack.appKey != null;
    _key = stack.key;
    if (stack.nodes.isEmpty) return const SizedBox.shrink();
    Widget navigator = Navigator(
      key: stack.key,
      restorationScopeId: stack.restorationId,
      transitionDelegate: claimed
          ? const _InstantTransitions()
          : const DefaultTransitionDelegate<Object?>(),
      pages: widget.nav._pagesFor(stack),
      observers: stack.observersFor(widget.nav),
      onDidRemovePage: (page) => widget.nav._removed(stack, page),
    );
    if (stack.owners.isNotEmpty) {
      // Screen stores (FR-59), created before any screen reads them.
      navigator = Stack(
        fit: StackFit.expand,
        children: [for (final owner in stack.owners) _owner(owner), navigator],
      );
    }
    return navigator;
  }
}

/// Navigators rebuilding in this frame only because Lucia changed their
/// pages. A navigator tells every route in it that "external state" changed
/// whenever it rebuilds, and each route then rebuilds its scope. Lucia's
/// routes build their page from their own [Page], which reaches them
/// through `changedInternalState`, so for these navigators that rebuild
/// would change nothing: [_LuciaRoute] skips it.
final _pagesOnlyNavigators = <NavigatorState>{};

void _pagesOnly(NavigatorState? navigator) {
  if (navigator == null || !_pagesOnlyNavigators.add(navigator)) return;
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => _pagesOnlyNavigators.remove(navigator),
  );
}

/// Adds and removes routes without animating them.
final class _InstantTransitions extends TransitionDelegate<Object?> {
  const _InstantTransitions();

  @override
  Iterable<RouteTransitionRecord> resolve({
    required List<RouteTransitionRecord> newPageRouteHistory,
    required Map<RouteTransitionRecord?, RouteTransitionRecord>
    locationToExitingPageRoute,
    required Map<RouteTransitionRecord?, List<RouteTransitionRecord>>
    pageRouteToPagelessRoutes,
  }) {
    final results = <RouteTransitionRecord>[];
    void exitAfter(RouteTransitionRecord? location) {
      final exiting = locationToExitingPageRoute[location];
      if (exiting == null) return;
      if (exiting.isWaitingForExitingDecision) {
        exiting.markForComplete();
        for (final pageless
            in pageRouteToPagelessRoutes[exiting] ??
                const <RouteTransitionRecord>[]) {
          if (pageless.isWaitingForExitingDecision) pageless.markForComplete();
        }
      }
      results.add(exiting);
      exitAfter(exiting);
    }

    exitAfter(null);
    for (final page in newPageRouteHistory) {
      if (page.isWaitingForEnteringDecision) page.markForAdd();
      results.add(page);
      exitAfter(page);
    }
    return results;
  }
}

/// The router's own observer on every navigator: links the routes of
/// pages built by a screen's `pageBuilder` to their screens (for results
/// and leave checks), and keeps the list of open dialogs and sheets.
final class _RouteWatch extends NavigatorObserver {
  _RouteWatch(this.nav);
  final Nav nav;

  void _added(Route<dynamic> route) {
    final settings = route.settings;
    if (settings is Page<Object?> && settings is! _NavPage) {
      final key = settings.key;
      if (key is ObjectKey) {
        final node = key.value;
        if (node is _PageNode && node.route == null) {
          node.route = route as Route<Object?>;
          route.popped.then(node.finish);
        }
      }
    }
    if (route is _DialogRoute || route is _SheetRoute) {
      nav._overlays.add(route as Route<Object?>);
    }
  }

  void _gone(Route<dynamic> route) => nav._overlays.remove(route);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _added(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _gone(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _gone(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _gone(oldRoute);
    if (newRoute != null) _added(newRoute);
  }
}

/// Skips the scope rebuild a navigator asks for when it rebuilt only
/// because its pages changed (see [_pagesOnlyNavigators]). Any other
/// navigator rebuild, such as one from the widgets above it, keeps
/// Flutter's behaviour.
mixin _LuciaRoute<T> on ModalRoute<T> {
  // What ModalRoute.of hands its readers: skipping is safe only while
  // none of it has changed.
  (bool, bool, bool)? _shown;

  (bool, bool, bool) get _status => (isCurrent, canPop, impliesAppBarDismissal);

  // The restoration id the route's scope is built from (see _ScopeId).
  _ScopeId? _scopeId;

  @override
  ValueListenable<String?> get restorationScopeId =>
      _scopeId ??= _ScopeId(this, super.restorationScopeId);

  @override
  void dispose() {
    _scopeId?.dispose();
    super.dispose();
  }

  @override
  void changedExternalState() {
    final status = _status;
    if (_pagesOnlyNavigators.contains(navigator)) {
      // A route on its way out has no readers left to tell.
      if (status == _shown || !isActive) return;
      // Only the route status changed: update what ModalRoute.of hands
      // out, without rebuilding the page itself.
      _shown = status;
      setState(() {});
      return;
    }
    _shown = status;
    super.changedExternalState();
  }

  @override
  void changedInternalState() {
    // ModalRoute rebuilds here only outside the build phase.
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _shown = _status;
    }
    super.changedInternalState();
  }

  // The barrier widget, kept while what it is built from stays the same.
  // The overlay rebuilds every route's barrier whenever a route comes or
  // goes; an uncoloured barrier (every page's) built from the same inputs
  // is the same widget, so that rebuild stops at it.
  Widget? _barrier;
  Object? _barrierInputs;

  @override
  Widget buildModalBarrier() {
    final color = barrierColor;
    if (color != null && color.a != 0 && !offstage) {
      // Animated with the route: built fresh, as Flutter does.
      return super.buildModalBarrier();
    }
    final inputs = (
      barrierDismissible,
      barrierLabel,
      semanticsDismissible,
      defaultTargetPlatform,
    );
    if (_barrier == null || inputs != _barrierInputs) {
      _barrierInputs = inputs;
      _barrier = super.buildModalBarrier();
    }
    return _barrier!;
  }
}

/// The restoration id a Lucia route's scope is built from: Flutter's own,
/// except when a page leaves.
///
/// Flutter clears a page's id as soon as the page starts leaving, so that
/// its restoration data is dropped. Clearing it rebuilds the leaving page's
/// restoration scope and every restorable widget in it (its Scaffold and
/// everything the Scaffold builds) in the pop frame, only for them to be
/// thrown away when the exit animation ends. Instead, the id the scope sees
/// stays, and the page's bucket is taken out of the navigator's data at
/// that moment: the data is dropped exactly as before (and a page that
/// comes back with the same id gets a fresh bucket), while the leaving
/// widgets keep a bucket to write to until they are disposed.
final class _ScopeId extends ChangeNotifier
    implements ValueListenable<String?> {
  _ScopeId(this.route, this.source) : _value = source.value {
    source.addListener(_sync);
  }

  final ModalRoute<Object?> route;
  final ValueListenable<String?> source;
  String? _value;

  /// Holds the buckets of a page that is leaving: outside the app's data.
  RestorationBucket? _holder;

  @override
  String? get value => _value;

  void _sync() {
    final next = source.value;
    if (next == _value) return;
    if (next == null && _detach()) return;
    _value = next;
    notifyListeners();
  }

  /// Takes the leaving page's bucket out of the app's restoration data,
  /// without rebuilding the page. False when Flutter's own way must run.
  bool _detach() {
    // Only a page's id is cleared just because it leaves (a page keeps its
    // id while it is in the navigator); a dialog's can go and come back.
    if (route.settings is! Page<Object?>) return false;
    final context = route.subtreeContext;
    if (context == null) return false;
    final bucket = context
        .getInheritedWidgetOfExactType<UnmanagedRestorationScope>()
        ?.bucket;
    if (bucket == null) return true; // restoration off: nothing to drop
    if (bucket.restorationId != _value) return false;
    (_holder ??= RestorationBucket.empty(
      restorationId: 'lucia_leaving',
      debugOwner: route,
    )).adoptChild(bucket);
    return true;
  }

  @override
  void dispose() {
    source.removeListener(_sync);
    _holder?.dispose();
    super.dispose();
  }
}

/// Whether [a] and [b] hold the same objects in the same order.
bool _same(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}

Widget _owner(_PageNode owner) {
  Widget scope = Scope(
    link: owner.link,
    create: owner.c!.screen.stores,
    child: const SizedBox.shrink(),
  );
  final below = owner.below;
  if (below != null) scope = Scope.linked(link: below, child: scope);
  return KeyedSubtree(key: ObjectKey(owner), child: scope);
}

class _ShellView extends StatelessWidget {
  const _ShellView({required this.nav, required this.node});
  final Nav nav;
  final _ShellNode node;

  @override
  Widget build(BuildContext context) =>
      node.shell.builder(context, node.stack.view(nav));
}

class _TabsNodeView extends StatefulWidget {
  const _TabsNodeView({required this.nav, required this.node});
  final Nav nav;
  final _TabsNode node;

  @override
  State<_TabsNodeView> createState() => _TabsNodeViewState();
}

class _TabsNodeViewState extends State<_TabsNodeView> {
  // What the last build showed: the frame rebuilds only when the selected
  // tab or the set of opened tabs changes, not on a push inside a tab.
  int _index = -1;
  List<_Stack?> _stacks = const [];

  @override
  void initState() {
    super.initState();
    widget.nav._delegate.addListener(_changed);
  }

  @override
  void dispose() {
    widget.nav._delegate.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final node = widget.node;
    if (node.index == _index && _same(_stacks, node.stacks)) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    _index = node.index;
    _stacks = List.of(node.stacks);
    final tabs = TabsView._(widget.nav, node);
    final container = node.tabs.container;
    if (container == null) {
      tabs.view = IndexedStack(
        index: node.index,
        sizing: StackFit.expand,
        children: [
          for (var i = 0; i < node.stacks.length; i++)
            if (node.stacks[i] case final stack?)
              // Hidden tabs do not animate or rebuild (FR-25).
              TickerMode(
                enabled: i == node.index,
                child: stack.view(widget.nav),
              )
            else
              const SizedBox.shrink(),
        ],
      );
    } else {
      tabs.view = container(context, tabs, [
        for (var i = 0; i < node.stacks.length; i++)
          if (node.stacks[i] case final stack?)
            stack.alive(widget.nav)
          else
            const SizedBox.shrink(),
      ]);
    }
    return node.tabs.builder(context, tabs);
  }
}

/// Keeps a tab's navigator alive inside a scrolling container (a
/// `PageView` drops pages that scroll away otherwise).
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({super.key, required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Asks before its screen leaves (FR-66): back (the system button, the iOS
/// edge swipe, Android's predictive back, the browser), `nav.go`,
/// `nav.replace`, `nav.backTo` and a tab reset.
///
/// While [enabled] is false, leaving is free and every back gesture works
/// as usual; while it is true, [check] decides, and may ask the user. It is
/// a `PopScope` for back, so it follows the same rules: system back and
/// `Navigator.maybePop` ask, `Navigator.pop` does not.
///
/// ```dart
/// LeaveGuard(
///   enabled: form.dirty,
///   check: (to) async => await nav.dialog<bool>(const DiscardDialog()) ?? false,
///   child: const EditForm(),
/// )
/// ```
///
/// Show the question with `nav.dialog` or `nav.sheet`: a navigation started
/// while the check waits cancels the one being checked. Guard redirects
/// that follow a store change (signing out) and `nav.screens = ...` do not
/// ask.
class LeaveGuard extends StatefulWidget {
  /// Asks [check] before the screen around [child] leaves, while
  /// [enabled].
  const LeaveGuard({
    super.key,
    required this.check,
    this.enabled = true,
    required this.child,
  });

  /// True lets the screen go, false keeps it. `to` is where the app is
  /// going, or null when it goes back past the first screen.
  final LeaveCheck check;

  /// Whether to ask; false leaves the screen free to go.
  final bool enabled;

  /// The screen's content.
  final Widget child;

  @override
  State<LeaveGuard> createState() => _LeaveGuardState();
}

class _LeaveGuardState extends State<LeaveGuard> {
  Nav? _nav;
  _PageNode? _node;
  late final _entry = _LeaveEntry(widget.check, widget.enabled);
  bool _asking = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final node = context.getInheritedWidgetOfExactType<_PageInfo>()?.node;
    final nav = context.getInheritedWidgetOfExactType<_NavScope>()?.nav;
    if (identical(node, _node) && identical(nav, _nav)) return;
    _unregister();
    if (node != null && nav != null) {
      node.leaves.add(_entry);
      nav._leaveGuards++;
      _node = node;
      _nav = nav;
    }
  }

  @override
  void didUpdateWidget(LeaveGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry
      ..check = widget.check
      ..enabled = widget.enabled;
  }

  @override
  void dispose() {
    _unregister();
    super.dispose();
  }

  void _unregister() {
    final node = _node;
    final nav = _nav;
    if (node != null && nav != null && node.leaves.remove(_entry)) {
      nav._leaveGuards--;
    }
    _node = null;
    _nav = null;
  }

  void _popped(bool didPop, Object? result) {
    if (didPop) return;
    final node = _node;
    final nav = _nav;
    if (node != null && nav != null) {
      nav._popAsked(node, result);
      return;
    }
    // Not a screen of the router (inside nav.dialog, a plain route).
    if (_asking) return;
    _asking = true;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    void finish(bool ok) {
      _asking = false;
      if (ok && mounted && (route?.isCurrent ?? true)) navigator.pop(result);
    }

    try {
      final answer = widget.check(null);
      if (answer is bool) {
        finish(answer);
      } else {
        answer.then(
          finish,
          onError: (Object e, StackTrace s) {
            Lucia.recordError(e, s, reason: 'a leave check failed');
            finish(false);
          },
        );
      }
    } on Object catch (e, s) {
      Lucia.recordError(e, s, reason: 'a leave check failed');
      finish(false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !widget.enabled,
    onPopInvokedWithResult: _popped,
    child: widget.child,
  );
}

/// A [PageRouteBuilder] that skips pages-only navigator rebuilds. A
/// built-in [ScreenTransition] is painted by one render object
/// ([_PresetMotion]) that animates without rebuilding.
final class _BuilderRoute extends PageRouteBuilder<Object?>
    with _LuciaRoute<Object?> {
  _BuilderRoute({
    required super.settings,
    required super.transitionDuration,
    required super.reverseTransitionDuration,
    required super.pageBuilder,
    required super.transitionsBuilder,
    required this.preset,
    super.opaque,
    super.barrierColor,
    super.barrierDismissible,
    super.maintainState,
  });

  /// The built-in transition, or null for a custom builder.
  final _Preset? preset;

  // The last transition built and what it was built from (see
  // _PlatformRoute.buildTransitions).
  Widget? _transition;
  Object? _transitionInputs;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final preset = this.preset;
    if (preset == null) {
      return super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    if (preset == _Preset.none) return child;
    if (child is! ListenableBuilder) {
      return _PresetMotion(preset: preset, animation: animation, child: child);
    }
    final inputs = (animation, child.child, child.listenable, preset);
    final last = _transition;
    if (last != null && inputs == _transitionInputs) return last;
    _transitionInputs = inputs;
    return _transition = _PresetMotion(
      preset: preset,
      animation: animation,
      child: child,
    );
  }
}

final class _NavPage extends Page<Object?> {
  const _NavPage({
    required LocalKey super.key,
    super.name,
    super.restorationId,
    required this.node,
    required this.kind,
    required this.transition,
    this.duration,
    required this.style,
    this.screen,
    required this.child,
  });

  final _Node node;
  final ScreenKind kind;
  final ScreenTransition transition;
  final Duration? duration;
  final NavStyle style;

  /// The screen, for its page options (none for containers and the
  /// not-found page).
  final ScreenBase? screen;
  final Widget child;

  @override
  Route<Object?> createRoute(BuildContext context) {
    late final Route<Object?> route;
    Widget content(BuildContext _) => (route.settings as _NavPage).child;
    final screen = this.screen;
    route = switch (kind) {
      ScreenKind.dialog => _DialogRoute<Object?>(
        settings: this,
        builder: content,
        style: style,
      ),
      ScreenKind.sheet => _SheetRoute<Object?>(
        settings: this,
        builder: content,
        style: style,
      ),
      ScreenKind.fullscreenDialog => _PlatformRoute(
        settings: this,
        builder: content,
        style: style,
        fullscreenDialog: true,
        screen: screen,
      ),
      ScreenKind.page when identical(transition, ScreenTransition.platform) =>
        _PlatformRoute(
          settings: this,
          builder: content,
          style: style,
          screen: screen,
        ),
      ScreenKind.page => _page(content),
    };
    final node = this.node;
    if (node is _PageNode) {
      node.route = route;
      route.popped.then(node.finish);
    }
    return route;
  }

  Route<Object?> _page(WidgetBuilder content) {
    final time = identical(transition, ScreenTransition.none)
        ? Duration.zero
        : duration ?? const Duration(milliseconds: 300);
    final screen = this.screen;
    return _BuilderRoute(
      settings: this,
      transitionDuration: time,
      reverseTransitionDuration: time,
      pageBuilder: (context, _, _) => content(context),
      transitionsBuilder: transition._builder ?? _noTransition,
      preset: transition._builder != null
          ? null
          : _Preset.values.byName(transition._name),
      opaque: screen?.opaque ?? true,
      barrierColor: screen?.barrierColor,
      barrierDismissible: screen?.barrierDismissible ?? false,
      maintainState: screen?.maintainState ?? true,
    );
  }

  static Widget _noTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondary,
    Widget child,
  ) => child;
}

class _NavScope extends InheritedWidget {
  const _NavScope({required this.nav, required super.child});
  final Nav nav;

  @override
  bool updateShouldNotify(_NavScope oldWidget) =>
      !identical(nav, oldWidget.nav);
}

class _PageInfo extends InheritedWidget {
  const _PageInfo({required this.node, required super.child});
  final _PageNode node;

  @override
  bool updateShouldNotify(_PageInfo oldWidget) =>
      !identical(node, oldWidget.node);
}

/// Router access from widgets.
extension NavContext on BuildContext {
  /// The app's [Nav].
  Nav get nav {
    final scope = getInheritedWidgetOfExactType<_NavScope>();
    if (scope == null) {
      throw FlutterError(
        'Lucia: no Nav above this widget. Use '
        'MaterialApp.router(routerConfig: nav) or WidgetsApp.router.',
      );
    }
    return scope.nav;
  }

  /// This screen as shown (location, path template, parameters, extra,
  /// fragment); null outside a screen.
  NavState? get navState {
    final node = getInheritedWidgetOfExactType<_PageInfo>()?.node;
    return node == null ? null : NavState._(node);
  }

  /// The query parameters of this screen's location.
  Map<String, String> get query =>
      getInheritedWidgetOfExactType<_PageInfo>()?.node.uri.queryParameters ??
      const {};

  /// The typed query parameter [query] of this screen's location (its
  /// default outside a screen).
  T param<T>(Query<T> query) {
    final uri = getInheritedWidgetOfExactType<_PageInfo>()?.node.uri;
    return query._value(uri ?? Uri());
  }

  /// The `extra` this screen was opened with, or null (also after a
  /// browser refresh or process restore: `extra` is not in the URL).
  T? extra<T>() {
    final value = getInheritedWidgetOfExactType<_PageInfo>()?.node.extra;
    return value is T ? value : null;
  }
}

/// Sends the app one "can the app handle back" signal per batch of
/// navigator changes instead of one per change.
///
/// A navigator dispatches a [NavigationNotification] after every change to
/// its history, and with pages a single push or pop changes it several
/// times; on Android the app passes each one to the platform
/// (`SystemNavigator.setFrameworkHandlesBack`, a platform message). The
/// notifications of one batch are dispatched one after another in the same
/// frame's post-frame callbacks: this keeps the last one's value and, once
/// they are done (a microtask), dispatches that one notification upward.
/// The app ends up with the same value it would have got last.
class _BackSignal extends StatefulWidget {
  const _BackSignal({required this.child});

  final Widget child;

  @override
  State<_BackSignal> createState() => _BackSignalState();
}

class _BackSignalState extends State<_BackSignal> {
  bool _scheduled = false;
  bool _canHandlePop = false;

  bool _heard(NavigationNotification notification) {
    if (notification is _SentBackSignal) return false;
    _canHandlePop = notification.canHandlePop;
    if (!_scheduled) {
      _scheduled = true;
      scheduleMicrotask(_send);
    }
    return true;
  }

  void _send() {
    _scheduled = false;
    if (!mounted) return;
    _SentBackSignal(canHandlePop: _canHandlePop).dispatch(context);
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<NavigationNotification>(
        onNotification: _heard,
        child: widget.child,
      );
}

/// The one notification [_BackSignal] sends on.
class _SentBackSignal extends NavigationNotification {
  const _SentBackSignal({required super.canHandlePop});
}
