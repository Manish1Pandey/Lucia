// State-only speed, 200 000 updates with one listener attached, no widgets.
// Two like-for-like rows:
//   plain:   each library's basic state holder; the derived value (count * 2)
//            is computed by hand, as every library can.
//   derived: a tracked derived value that recomputes by itself. Only the
//            libraries that have one: Lucia, Riverpod, MobX, signals.
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get/get.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:mobx/mobx.dart'
    as mobx
    show Action, Computed, Observable, reaction;
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:redux/redux.dart' as redux;
import 'package:signals_flutter/signals_flutter.dart'
    as sig
    show computed, effect, signal;

const n = 200000;

class Counter extends Notifier<int> {
  @override
  int build() => 0;
  void set(int v) => state = v;
}

class CounterCubit extends Cubit<int> {
  CounterCubit() : super(0);
  void set(int v) => emit(v);
}

Future<int> lucia() async {
  // derived
  final count = Cell(0);
  final doubled = Derived(() => count.state * 2);
  var sink = 0;
  doubled.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += doubled.state;
  }
  return sink;
}

Future<int> riverpod() async {
  // derived
  final counter = NotifierProvider<Counter, int>(Counter.new);
  final doubled = Provider<int>((ref) => ref.watch(counter) * 2);
  final container = ProviderContainer();
  var sink = 0;
  container.listen(doubled, (_, _) => sink++);
  final notifier = container.read(counter.notifier);
  for (var i = 1; i <= n; i++) {
    notifier.set(i);
    sink += container.read(doubled);
  }
  container.dispose();
  return sink;
}

Future<int> bloc() async {
  final cubit = CounterCubit();
  var sink = 0;
  final sub = cubit.stream.listen((_) => sink++);
  for (var i = 1; i <= n; i++) {
    cubit.set(i);
    sink += cubit.state * 2; // no derived values in BLoC: computed by hand
  }
  await Future<void>.delayed(Duration.zero); // deliver queued stream events
  await sub.cancel();
  await cubit.close();
  return sink;
}

Future<int> getx() async {
  final count = 0.obs;
  var sink = 0;
  final worker = ever<int>(count, (_) => sink++);
  for (var i = 1; i <= n; i++) {
    count.value = i;
    sink += count.value * 2; // no computed values in GetX: computed by hand
  }
  await Future<void>.delayed(Duration.zero);
  worker.dispose();
  return sink;
}

class CounterModel extends ChangeNotifier {
  int value = 0;
  void set(int v) {
    value = v;
    notifyListeners();
  }
}

Future<int> provider() async {
  final model = CounterModel();
  var sink = 0;
  model.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    model.set(i);
    sink += model.value * 2; // no derived values in ChangeNotifier: by hand
  }
  model.dispose();
  return sink;
}

Future<int> mobxRun() async {
  // derived
  final count = mobx.Observable(0);
  final doubled = mobx.Computed(() => count.value * 2);
  final set = mobx.Action((int v) => count.value = v);
  var sink = 0;
  final stop = mobx.reaction((_) => doubled.value, (_) => sink++);
  for (var i = 1; i <= n; i++) {
    set([i]);
    sink += doubled.value;
  }
  stop();
  return sink;
}

Future<int> signals() async {
  // derived
  final count = sig.signal(0);
  final doubled = sig.computed(() => count.value * 2);
  var sink = -1; // an effect also runs once when created; not an update
  final stop = sig.effect(() {
    doubled.value;
    sink++;
  });
  for (var i = 1; i <= n; i++) {
    count.value = i;
    sink += doubled.value;
  }
  stop();
  return sink;
}

Future<int> reduxRun() async {
  final store = redux.Store<int>(
    (_, action) => action as int,
    initialState: 0,
    syncStream: true,
  );
  var sink = 0;
  final sub = store.onChange.listen((_) => sink++);
  for (var i = 1; i <= n; i++) {
    store.dispatch(i);
    sink += store.state * 2; // selectors by hand
  }
  await sub.cancel();
  await store.teardown();
  return sink;
}

// ---- plain row: basic holder + listener, derived value by hand ----

Future<int> luciaPlain() async {
  final count = Cell(0);
  var sink = 0;
  count.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += count.state * 2;
  }
  return sink;
}

/// The same loop with Lucia's opt-in lean int cell (additive API, same
/// same-value check as `Cell`).
Future<int> luciaLeanPlain() async {
  final count = LeanIntCell(0);
  var sink = 0;
  count.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += count.value * 2;
  }
  return sink;
}

Future<int> riverpodPlain() async {
  final counter = NotifierProvider<Counter, int>(Counter.new);
  final container = ProviderContainer();
  var sink = 0;
  container.listen(counter, (_, _) => sink++);
  final notifier = container.read(counter.notifier);
  for (var i = 1; i <= n; i++) {
    notifier.set(i);
    sink += container.read(counter) * 2;
  }
  container.dispose();
  return sink;
}

Future<int> mobxPlain() async {
  final count = mobx.Observable(0);
  final set = mobx.Action((int v) => count.value = v);
  var sink = 0;
  final stop = mobx.reaction((_) => count.value, (_) => sink++);
  for (var i = 1; i <= n; i++) {
    set([i]);
    sink += count.value * 2;
  }
  stop();
  return sink;
}

Future<int> signalsPlain() async {
  final count = sig.signal(0);
  var sink = -1; // an effect also runs once when created; not an update
  final stop = sig.effect(() {
    count.value;
    sink++;
  });
  for (var i = 1; i <= n; i++) {
    count.value = i;
    sink += count.value * 2;
  }
  stop();
  return sink;
}

/// Each library's basic holder, value computed by hand.
final plainRow = <String, Future<int> Function()>{
  'Lucia': luciaPlain,
  'Riverpod': riverpodPlain,
  'BLoC': bloc,
  'GetX': getx,
  'Provider': provider,
  'MobX': mobxPlain,
  'signals': signalsPlain,
  'Redux': reduxRun,
};

/// Tracked derived values: only the libraries that have them.
final derivedRow = <String, Future<int> Function()>{
  'Lucia': lucia,
  'Riverpod': riverpod,
  'MobX': mobxRun,
  'signals': signals,
};
