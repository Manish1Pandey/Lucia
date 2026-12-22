import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:lucia/src/core.dart';

import 'watch.dart' show reassembleLucia;

/// The tracking machinery shared by [Watch], [WatchWidget] and
/// [WatchStatefulWidget]: records the stores (and Flutter listenables) a
/// build reads and marks the element dirty when one of them changes.
///
/// One instance per widget; it allocates nothing on a rebuild that reads
/// the same sources. Not exported from `flutter_lucia.dart`.
final class TrackedCore {
  /// Creates the core for [_element].
  TrackedCore(this._element, {this.warnIfNoReads = true}) {
    // Set here, not by a lazy initializer: a lazy one costs a getter in
    // web builds, and every core builds its tracker anyway.
    _tracker = Tracker(_onStale);
  }

  /// Debug only: whether to warn when the first build reads nothing.
  /// Off for widgets that read through another tracker ([WatchWhen]).
  final bool warnIfNoReads;
  bool _checkedReads = false;

  /// Rebuilds the widget as a store change would (deferred if a build is
  /// running, skipped while hidden).
  void requestRebuild() => _onStale();

  final Element _element;
  late Tracker _tracker;
  bool _scheduled = false;
  bool _missedWhileHidden = false;
  ValueListenable<TickerModeData>? _visible;
  _ListenableDeps? _deps;

  /// The core whose build is running right now, for `Listenable.watch`.
  static TrackedCore? _building;

  /// Re-reads the `TickerMode` notifier (call from `didChangeDependencies`).
  void updateVisibility() {
    final visible = TickerMode.getValuesNotifier(_element);
    if (identical(visible, _visible)) return;
    _visible?.removeListener(_onVisibility);
    _visible = visible..addListener(_onVisibility);
  }

  bool get _isVisible => _visible?.value.enabled ?? true;

  /// Call from `activate`: a widget moved (GlobalKey) under another
  /// `TickerMode` gets no `didChangeDependencies`, so re-read the notifier
  /// here and catch up a change missed while hidden.
  void activate() {
    updateVisibility();
    if (_missedWhileHidden && _isVisible) {
      _missedWhileHidden = false;
      _element.markNeedsBuild();
    }
  }

  /// FR-25: hidden screens (TickerMode off, e.g. a route under another)
  /// skip rebuilds and catch up once when shown again.
  void _onVisibility() {
    if (_isVisible && _missedWhileHidden) {
      _missedWhileHidden = false;
      _onStale();
    }
  }

  // Runs on every relevant change, so it allocates nothing (only a change
  // made during a build allocates one tear-off): it marks the
  // element dirty directly (what `setState` does after its callback) and,
  // only when a build is in progress, defers that to after the frame.
  void _onStale() {
    if (_scheduled || !_element.mounted) return;
    final visible = _visible;
    if (visible != null && !visible.value.enabled) {
      _missedWhileHidden = true;
      return;
    }
    // Cached after the first change on the VM: `SchedulerBinding.instance`
    // is a checked static read there. On the web it is a plain global read,
    // so the cache would only add code.
    final binding = kIsWeb
        ? SchedulerBinding.instance
        : _binding ??= SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      _scheduled = true;
      binding.addPostFrameCallback(_rebuildAfterFrame);
    } else {
      _element.markNeedsBuild();
    }
  }

  SchedulerBinding? _binding;

  // A method, not a cached closure: this runs only for a change made while
  // a frame is building, and a late closure field costs more code than the
  // one tear-off allocated then.
  void _rebuildAfterFrame(Duration _) {
    _scheduled = false;
    if (_element.mounted) _element.markNeedsBuild();
  }

  /// Runs `fn(context)` (a build) and records what it reads. Not generic:
  /// a generic method costs a call stub in web builds.
  Widget run(
    Widget Function(BuildContext context) fn,
    BuildContext context,
  ) {
    _missedWhileHidden = false;
    if (_visible == null) updateVisibility();
    final saved = _building;
    _building = this;
    final Widget result;
    try {
      result = _tracker.trackWith(fn, context);
    } catch (_) {
      _building = saved;
      _deps?._finish();
      rethrow;
    }
    _building = saved;
    _deps?._finish();
    // Debug only: the whole check, flag included, is inside the assert.
    assert(_checkedReads || _debugReadSomething());
    return result;
  }

  /// Debug only: the mounted elements whose build is tracked, for
  /// [debugQuietIfTrackedBelow].
  static final Expando<TrackedCore> _debugCores = Expando('lucia.tracked');

  /// Debug only: elements marked by [debugQuietIfTrackedBelow].
  static final Expando<bool> _debugQuietBelow = Expando('lucia.quiet');

  /// Debug only (call inside `assert`, before the first build): when the
  /// first build of [element] reads nothing, warn only if no tracked widget
  /// (`Watch`, `WatchWidget`, ...) was built below it in the same frame.
  /// For `Scope.watch`, whose builder may only lay out the screen and leave
  /// every read to nested `Watch`es.
  static bool debugQuietIfTrackedBelow(Element element) {
    _debugQuietBelow[element] = true;
    return true;
  }

  /// Debug only: warns once per widget type when the first build read no
  /// store, derived value or Flutter listenable, so it can never rebuild.
  bool _debugReadSomething() {
    _checkedReads = true;
    _debugCores[_element] = this;
    if (!warnIfNoReads || !debugTrackerReadNothing(_tracker)) return true;
    if (_deps != null && _deps!._current.isNotEmpty) return true;
    // An InheritedWidget read (MediaQuery.of) also rebuilds it.
    for (final p in _element.toDiagnosticsNode().getProperties()) {
      if (p.name == 'dependencies') return true;
    }
    if (_debugQuietBelow[_element] ?? false) {
      // The children build after this build returns: look once the frame
      // is done.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (_element.mounted && !_debugTrackedBelow()) _debugWarnNoReads();
      });
      return true;
    }
    _debugWarnNoReads();
    return true;
  }

  /// Debug only: whether a tracked widget is mounted below this one.
  /// Walks at most a few thousand elements, once per widget.
  bool _debugTrackedBelow() {
    var budget = 5000;
    var found = false;
    void visit(Element element) {
      if (found || budget-- <= 0) return;
      if (_debugCores[element] != null) {
        found = true;
        return;
      }
      element.visitChildren(visit);
    }

    _element.visitChildren(visit);
    return found;
  }

  void _debugWarnNoReads() {
    final type = _element.widget.runtimeType;
    if (!_warnedNoReads.add(type)) return;
    Lucia.logger.w(
      'Lucia: a $type built without reading any store, so it will never '
      'update. Read a cell with .value (a store, Derived or AsyncCell '
      "with .state) inside its builder (Watch((context) => "
      "Text('\${cell.value}'))), or use a plain widget if nothing changes.",
    );
  }

  /// Stops listening to everything.
  void dispose() {
    _visible?.removeListener(_onVisibility);
    _tracker.unsubscribe();
    _deps?._dispose();
  }
}

/// Widget types already warned about for reading nothing (debug only).
final Set<Type> _warnedNoReads = {};

/// Forgets the warned types, so a test can see the warning again.
@visibleForTesting
void debugResetNoReadWarnings() => _warnedNoReads.clear();

/// The Flutter [Listenable]s a build watched, diffed after every build so
/// a listenable that is no longer read stops notifying.
final class _ListenableDeps {
  _ListenableDeps(this._onChange);
  final VoidCallback _onChange;
  List<Listenable> _current = [];
  List<Listenable> _next = [];

  void _add(Listenable listenable) {
    for (var i = 0; i < _next.length; i++) {
      if (identical(_next[i], listenable)) return;
    }
    _next.add(listenable);
  }

  void _finish() {
    final current = _current;
    final next = _next;
    for (final l in current) {
      if (!next.any((n) => identical(n, l))) l.removeListener(_onChange);
    }
    for (final l in next) {
      if (!current.any((c) => identical(c, l))) l.addListener(_onChange);
    }
    _current = next;
    _next = current..clear();
  }

  void _dispose() {
    for (final l in _current) {
      l.removeListener(_onChange);
    }
    _current.clear();
  }
}

/// Makes the widget being built rebuild when [listenable] notifies.
void _watchListenable(Listenable listenable) {
  final core = TrackedCore._building;
  if (core == null) {
    throw FlutterError(
      'Lucia: listenable.watch(context) works only while a Watch, '
      'WatchWidget or WatchStatefulWidget is building.\n'
      'Call it inside Watch((context) => ...) or in the build method of a '
      'WatchWidget. Outside a build, use listenable.addListener.',
    );
  }
  (core._deps ??= _ListenableDeps(core._onStale))._add(listenable);
}

/// Lets a build depend on any Flutter [Listenable]: a `ScrollController`,
/// an `AnimationController`, a `FocusNode`, a third-party `ChangeNotifier`.
/// Works inside [Watch], [WatchWidget] and [WatchStatefulWidget].
///
/// ```dart
/// Watch((context) {
///   scroll.watch(context);                       // rebuild on scroll
///   return Text('${scroll.offset}');
/// })
/// ```
extension ListenableWatch on Listenable {
  /// Rebuilds the widget being built when this notifies. [context] is the
  /// build context (it reads like `provider`'s `context.watch`). The widget
  /// stops listening when it no longer calls this, and when it is removed.
  void watch(BuildContext context) => _watchListenable(this);
}

/// [ListenableWatch] for a [ValueListenable]: also returns the value.
///
/// ```dart
/// final n = notifier.watch(context);   // rebuilds when it changes
/// ```
extension ValueListenableWatch<T> on ValueListenable<T> {
  /// Returns [value] and rebuilds the widget being built when it changes.
  T watch(BuildContext context) {
    _watchListenable(this);
    return value;
  }
}

/// A widget whose `build` is tracked like [Watch]'s builder: every store
/// `.state` / `.select` read in it (and every `listenable.watch(context)`)
/// rebuilds it when that changes. No wrapper, no extra nesting.
///
/// ```dart
/// class Total extends WatchWidget {
///   const Total({super.key});
///   @override
///   Widget build(BuildContext context) =>
///       Text('${context.of<CartStore>().total.state}');
/// }
/// ```
///
/// It is one element, like [Watch] (and no `State` object). Use
/// [WatchStatefulWidget] when the widget needs a `State`.
abstract class WatchWidget extends StatelessWidget {
  /// Creates a tracked widget.
  const WatchWidget({super.key});

  @override
  StatelessElement createElement() => _WatchElement(this);
}

class _WatchElement extends StatelessElement {
  _WatchElement(WatchWidget super.widget);

  late final TrackedCore _core = TrackedCore(this);

  static Widget _build(BuildContext e) =>
      // ignore: invalid_use_of_protected_member
      (e.widget as StatelessWidget).build(e);

  @override
  Widget build() => _core.run(_build, this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _core.updateVisibility();
  }

  @override
  void activate() {
    super.activate();
    _core.activate();
  }

  @override
  void reassemble() {
    super.reassemble();
    reassembleLucia();
  }

  @override
  void unmount() {
    _core.dispose();
    super.unmount();
  }
}

/// A [StatefulWidget] whose `State.build` is tracked like [Watch]'s
/// builder, so the State can hold [CellsState] cells and read stores
/// without a `Watch` inside `build`.
///
/// ```dart
/// class Counter extends WatchStatefulWidget {
///   const Counter({super.key});
///   @override
///   State<Counter> createState() => _CounterState();
/// }
///
/// class _CounterState extends State<Counter> with CellsState {
///   late final count = cell(0);
///   @override
///   Widget build(BuildContext context) => GestureDetector(
///     onTap: () => count.set(count.state + 1),
///     child: Text('${count.state}'),     // tracked: no Watch needed
///   );
/// }
/// ```
abstract class WatchStatefulWidget extends StatefulWidget {
  /// Creates a tracked stateful widget.
  const WatchStatefulWidget({super.key});

  @override
  StatefulElement createElement() => _WatchStatefulElement(this);
}

class _WatchStatefulElement extends StatefulElement {
  _WatchStatefulElement(WatchStatefulWidget super.widget);

  late final TrackedCore _core = TrackedCore(this);

  static Widget _build(BuildContext e) =>
      // ignore: invalid_use_of_protected_member
      (e as StatefulElement).state.build(e);

  @override
  Widget build() => _core.run(_build, this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _core.updateVisibility();
  }

  @override
  void activate() {
    super.activate();
    _core.activate();
  }

  @override
  void reassemble() {
    super.reassemble();
    reassembleLucia();
  }

  @override
  void unmount() {
    _core.dispose();
    super.unmount();
  }
}
