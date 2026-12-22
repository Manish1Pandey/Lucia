// Collections: a list of 10,000 items, then 10,000 appends, one listener,
// the length read after each append. Each library's idiomatic list:
// changed in place where the library has that (Lucia ListCell, GetX RxList,
// MobX ObservableList, signals listSignal, Provider's mutable list +
// notifyListeners), copied where it does not (Riverpod, BLoC, Redux:
// immutable state by design).
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get/get.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:mobx/mobx.dart' as mobx show Action, ObservableList, reaction;
import 'package:redux/redux.dart' as redux;
import 'package:signals_flutter/signals_flutter.dart'
    as sig
    show SignalsObserver, effect, listSignal;

const start = 10000;
const n = 10000;
final seed = List<int>.generate(start, (i) => i);

class Items extends Notifier<List<int>> {
  @override
  List<int> build() => seed;
  void add(int v) => state = [...state, v];
}

class ItemsCubit extends Cubit<List<int>> {
  ItemsCubit() : super(seed);
  void add(int v) => emit([...state, v]);
}

class ItemsModel extends ChangeNotifier {
  final items = List<int>.of(seed);
  void add(int v) {
    items.add(v);
    notifyListeners();
  }
}

Future<int> lucia() async {
  final items = ListCell<int>(seed);
  var sink = 0;
  items.addListener(() => sink++);
  for (var i = 0; i < n; i++) {
    items.add(i);
    sink += items.length;
  }
  return sink;
}

Future<int> riverpod() async {
  final provider = NotifierProvider<Items, List<int>>(Items.new);
  final container = ProviderContainer();
  var sink = 0;
  container.listen(provider, (_, _) => sink++);
  final notifier = container.read(provider.notifier);
  for (var i = 0; i < n; i++) {
    notifier.add(i);
    sink += container.read(provider).length;
  }
  container.dispose();
  return sink;
}

Future<int> bloc() async {
  final cubit = ItemsCubit();
  var sink = 0;
  final sub = cubit.stream.listen((_) => sink++);
  for (var i = 0; i < n; i++) {
    cubit.add(i);
    sink += cubit.state.length;
  }
  await Future<void>.delayed(Duration.zero);
  await sub.cancel();
  await cubit.close();
  return sink;
}

Future<int> getx() async {
  final items = List<int>.of(seed).obs;
  var sink = 0;
  final worker = ever<List<int>>(items, (_) => sink++);
  for (var i = 0; i < n; i++) {
    items.add(i);
    sink += items.length;
  }
  await Future<void>.delayed(Duration.zero);
  worker.dispose();
  return sink;
}

Future<int> provider() async {
  final model = ItemsModel();
  var sink = 0;
  model.addListener(() => sink++);
  for (var i = 0; i < n; i++) {
    model.add(i);
    sink += model.items.length;
  }
  model.dispose();
  return sink;
}

Future<int> mobxRun() async {
  final items = mobx.ObservableList<int>.of(seed);
  final add = mobx.Action(items.add);
  var sink = 0;
  final stop = mobx.reaction((_) => items.length, (_) => sink++);
  for (var i = 0; i < n; i++) {
    add([i]);
    sink += items.length;
  }
  stop();
  return sink;
}

Future<int> signals() async {
  final items = sig.listSignal<int>(List<int>.of(seed));
  var sink = -1; // the effect runs once when created
  final stop = sig.effect(() {
    items.length;
    sink++;
  });
  for (var i = 0; i < n; i++) {
    items.add(i);
    sink += items.length;
  }
  stop();
  return sink;
}

Future<int> reduxRun() async {
  final store = redux.Store<List<int>>(
    (state, action) => [...state, action as int],
    initialState: seed,
    syncStream: true,
  );
  var sink = 0;
  final sub = store.onChange.listen((_) => sink++);
  for (var i = 0; i < n; i++) {
    store.dispatch(i);
    sink += store.state.length;
  }
  await sub.cancel();
  await store.teardown();
  return sink;
}

/// Each library's idiomatic list.
/// The same loop with Lucia's int-specialised list holder (additive API).
Future<int> luciaInt() async {
  final items = IntListCell(seed);
  var sink = 0;
  items.addListener(() => sink++);
  for (var i = 0; i < n; i++) {
    items.add(i);
    sink += items.length;
  }
  return sink;
}

final collectionRow = <String, Future<int> Function()>{
  'Lucia': lucia,
  'Riverpod': riverpod,
  'BLoC': bloc,
  'GetX': getx,
  'Provider': provider,
  'MobX': mobxRun,
  'signals': signals,
  'Redux': reduxRun,
  'signals-noobs': () => withoutSignalsObserver(signals),
};

/// The listener-call check: sum of lengths start+1 .. start+n.
const collectionLengths = n * start + n * (n + 1) ~/ 2;

/// signals with its default debug observer off (fill 2026-12-21): in debug
/// builds (flutter test) signals 7 sets `SignalsObserver.instance` to a
/// DevTools observer that logs every update with the value's toString;
/// release builds have none. Measured both ways.
Future<int> withoutSignalsObserver(Future<int> Function() run) async {
  final saved = sig.SignalsObserver.instance;
  sig.SignalsObserver.instance = null;
  try {
    return await run();
  } finally {
    sig.SignalsObserver.instance = saved;
  }
}
