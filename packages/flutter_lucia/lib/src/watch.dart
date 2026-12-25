import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:lucia/src/core.dart';

import 'debug_checks.dart';
import 'watch_widget.dart' show TrackedCore;

/// Runs [then] after the current frame if a build is in progress, otherwise
/// now. Store changes during a build must not rebuild or fire effects
/// mid-build.
void _outsideBuild(void Function() then) {
  final binding = SchedulerBinding.instance;
  if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
    binding.addPostFrameCallback((_) => then());
  } else {
    then();
  }
}

/// Rebuilds when any store state it read during its last build changes
/// (FR-09). Use `store.select(...)` to depend on one slice only (FR-10).
///
/// ```dart
/// Watch((context) => Text('${context.of<CounterStore>().state}'))
/// ```
class Watch extends StatefulWidget {
  /// Creates a watching builder.
  const Watch(this.builder, {super.key}) : childBuilder = null, child = null;

  /// Like the default constructor, but [child] is built once by the parent
  /// and handed to [builder] on every rebuild, so a heavy subtree that does
  /// not depend on the stores is not rebuilt (like `Consumer`'s `child`).
  ///
  /// ```dart
  /// Watch.child(
  ///   (context, child) => Row(children: [Text('${n.state}'), child!]),
  ///   child: const HeavyChart(),
  /// )
  /// ```
  const Watch.child(this.childBuilder, {required this.child, super.key})
    : builder = _noBuilder;

  /// Builds the subtree. Every `.state` / `.select` read here is tracked.
  /// (Not used by [Watch.child], whose function is [childBuilder].)
  final Widget Function(BuildContext context) builder;

  /// The builder of [Watch.child], or null.
  final Widget Function(BuildContext context, Widget? child)? childBuilder;

  /// The subtree of [Watch.child] that is not rebuilt, or null.
  final Widget? child;

  @override
  State<Watch> createState() => _WatchState();
}

/// The `Watch` of `Scope.watch`: its builder may only lay out the screen
/// and leave every read to nested `Watch`es, so the "read nothing" warning
/// fires only when nothing below it is tracked either. Not exported from
/// `flutter_lucia.dart`.
Widget scopeWatch(Widget Function(BuildContext context) builder) {
  assert(() {
    _debugScopeBuilders[builder] = true;
    return true;
  }());
  return Watch(builder);
}

/// Debug only: the builders made by [scopeWatch].
final Expando<bool> _debugScopeBuilders = Expando('lucia.scopeWatch');

Widget _noBuilder(BuildContext context) => const SizedBox.shrink();

class _WatchState extends State<Watch> {
  late TrackedCore _core;

  @override
  void initState() {
    super.initState();
    _core = TrackedCore(context as Element);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    assert(debugInstallLuciaChecks());
    assert(
      !(_debugScopeBuilders[widget.builder] ?? false) ||
          TrackedCore.debugQuietIfTrackedBelow(context as Element),
    );
    _core.updateVisibility();
  }

  @override
  void activate() {
    super.activate();
    _core.activate();
  }

  late final Widget Function(BuildContext) _withChild = (context) =>
      widget.childBuilder!(context, widget.child);

  @override
  void reassemble() {
    super.reassemble();
    reassembleLucia();
  }

  @override
  Widget build(BuildContext context) => _core.run(
    widget.childBuilder == null ? widget.builder : _withChild,
    context,
  );

  @override
  void dispose() {
    _core.dispose();
    super.dispose();
  }
}

/// Adapts any store to Flutter's [ValueListenable] (FR-29), for widgets such
/// as `ValueListenableBuilder` or `AnimatedBuilder`.
extension ReadableListenable<T> on Readable<T> {
  /// This store as a [ValueListenable]. The same object is returned on
  /// every call.
  ValueListenable<T> get listenable =>
      (_listenables[this] ??= _ReadableListenable<T>(this))
          as ValueListenable<T>;
}

bool _reassembling = false;

/// Hot reload (State.reassemble runs only in debug builds): recomputes the
/// live `Derived` values once per reload, however many Watch, React and
/// Scope widgets are mounted. Not exported from `flutter_lucia.dart`.
void reassembleLucia() {
  if (_reassembling) return;
  _reassembling = true;
  // The element walk is synchronous, so a microtask runs after all of it.
  scheduleMicrotask(() => _reassembling = false);
  debugReassembleDerived();
}

final Expando<Object> _listenables = Expando('lucia.listenable');

class _ReadableListenable<T> implements ValueListenable<T> {
  _ReadableListenable(this._source);
  final Readable<T> _source;

  @override
  T get value => _source.peek;

  @override
  void addListener(VoidCallback listener) => _source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _source.removeListener(listener);
}

/// Runs a side effect when a watched value changes, without rebuilding
/// (FR-11). Never runs during a build, and not for the initial value.
///
/// ```dart
/// React(
///   watch: (context) => context.of<AuthStore>().state.isLoggedIn,
///   when: (was, now) => was && !now,
///   then: (context, _) => Navigator.of(context).popUntil((r) => r.isFirst),
///   child: const HomePage(),
/// )
/// ```
class React<T> extends StatefulWidget {
  /// Creates a side-effect listener.
  const React({
    super.key,
    required this.watch,
    required this.then,
    this.when,
    required this.child,
  });

  /// The value to watch. Reads inside are tracked like in [Watch].
  final T Function(BuildContext context) watch;

  /// Optional filter: [then] runs only when this returns true.
  final bool Function(T previous, T next)? when;

  /// The side effect.
  final void Function(BuildContext context, T value) then;

  /// The subtree, built once and not rebuilt by changes.
  final Widget child;

  @override
  State<React<T>> createState() => _ReactState<T>();
}

class _ReactState<T> extends State<React<T>> {
  late final Tracker _tracker = Tracker(_onStale);
  late T _value;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    assert(debugInstallLuciaChecks());
    if (_started) return;
    _started = true;
    _value = _tracker.track(() => widget.watch(context));
  }

  @override
  void didUpdateWidget(React<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new `watch` may read other stores: follow those from now on, and
    // compare later changes with what the new `watch` returns now. `then`
    // does not run for the switch itself.
    if (_started && !identical(widget.watch, oldWidget.watch)) {
      _value = _tracker.track(() => widget.watch(context));
    }
  }

  void _onStale() {
    if (!mounted) return;
    final previous = _value;
    final next = _tracker.track(() => widget.watch(context));
    _value = next;
    if (next == previous) return;
    final when = widget.when;
    if (when != null && !when(previous, next)) return;
    _outsideBuild(() {
      if (mounted) widget.then(context, next);
    });
  }

  @override
  void dispose() {
    _tracker.unsubscribe();
    super.dispose();
  }

  @override
  void reassemble() {
    super.reassemble();
    reassembleLucia();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
