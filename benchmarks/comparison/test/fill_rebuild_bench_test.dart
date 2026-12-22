// Rows 17/18 for all 8 libraries (fill 2026-12-21): the method of
// watch_rebuild_rotated_bench_test.dart / tiesweep_rebuild_bench_test.dart
// (shared warm-up, every contender in one process, order rotated by ROT,
// median of 5 runs of 200 pump steps), with BLoC, Riverpod and Redux added
// next to the contenders that already existed (Lucia, Provider, GetX,
// signals, MobX) and the no-library setState floor. Each rival is its
// documented widget: BlocBuilder over a Cubit, Riverpod Consumer +
// ref.watch under a ProviderScope, Redux StoreConnector under a
// StoreProvider. List add: BLoC, Riverpod and Redux copy the list (their
// state is immutable by design), the others change it in place.
//
// The new contenders' builders count their builds; the test fails if a
// run does not rebuild once per step. Method change for every contender
// (see _run): one microtask turn between change and pump.
//
// Added 2026-12-21 (widgets2): Lucia's opt-in `WatchText` (counter and
// list length; no widget rebuilds, so the shown text is checked instead of
// a build count) and Provider `Selector` on the list length (Provider's
// documented way to rebuild only on one field). The old contenders are
// unchanged. No rival documents a no-rebuild text widget: GetX `Obx`,
// MobX `Observer`, signals `Watch`/`SignalBuilder`, BLoC `BlocBuilder`,
// Riverpod `Consumer` and Redux `StoreConnector` all rebuild a `Text` at
// the leaf, as here.
//
// Run: flutter test --dart-define=ROT=n test/fill_rebuild_bench_test.dart
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart' as bloc;
import 'package:flutter_lucia/flutter_lucia.dart' as lucia;
import 'package:flutter_redux/flutter_redux.dart' as fredux;
import 'package:flutter_riverpod/flutter_riverpod.dart' as rp;
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart' as provider;
import 'package:redux/redux.dart' as redux;
import 'package:signals_flutter/signals_flutter.dart' as signals;

import 'watch_rebuild_bench_test.dart' as b;

const rot = int.fromEnvironment('ROT');

Widget _host(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

int builds = 0;

// ---------------------------------------------------------------- counter

class _CounterCubit extends bloc.Cubit<int> {
  _CounterCubit() : super(0);
  void increment() => emit(state + 1);
}

b.Contender blocCounter() {
  final cubit = _CounterCubit();
  return b.Contender(
    _host(
      bloc.BlocProvider<_CounterCubit>.value(
        value: cubit,
        child: bloc.BlocBuilder<_CounterCubit, int>(
          builder: (_, count) {
            builds++;
            return Text('$count');
          },
        ),
      ),
    ),
    cubit.increment,
    dispose: cubit.close,
  );
}

class _Counter extends rp.Notifier<int> {
  @override
  int build() => 0;
  void increment() => state++;
}

final _counterProvider = rp.NotifierProvider<_Counter, int>(_Counter.new);

b.Contender riverpodCounter() {
  final container = rp.ProviderContainer();
  final counter = container.read(_counterProvider.notifier);
  return b.Contender(
    _host(
      rp.UncontrolledProviderScope(
        container: container,
        child: rp.Consumer(
          builder: (_, ref, _) {
            builds++;
            return Text('${ref.watch(_counterProvider)}');
          },
        ),
      ),
    ),
    counter.increment,
    dispose: container.dispose,
  );
}

class _Increment {
  const _Increment();
}

int _counterReducer(int state, dynamic action) =>
    action is _Increment ? state + 1 : state;

b.Contender reduxCounter() {
  final store = redux.Store<int>(_counterReducer, initialState: 0);
  return b.Contender(
    _host(
      fredux.StoreProvider<int>(
        store: store,
        child: fredux.StoreConnector<int, int>(
          converter: (s) => s.state,
          builder: (_, count) {
            builds++;
            return Text('$count');
          },
        ),
      ),
    ),
    () => store.dispatch(const _Increment()),
    dispose: store.teardown,
  );
}

/// signals 7.1 deprecates `Watch` (used by the existing signals contender)
/// for `SignalBuilder`; both are measured.
b.Contender signalsBuilderCounter() {
  final count = signals.signal(0);
  return b.Contender(
    _host(
      signals.SignalBuilder(
        builder: (_) {
          builds++;
          return Text('${count.value}');
        },
      ),
    ),
    () => count.value++,
    dispose: count.dispose,
  );
}

// ------------------------------------------------- list add (shop "Add")

b.Contender signalsBuilderList() {
  final cart = signals.listSignal<int>([]);
  return b.Contender(
    _host(
      signals.SignalBuilder(
        builder: (_) {
          builds++;
          return Text('${cart.length}');
        },
      ),
    ),
    () => cart.add(1),
    dispose: cart.dispose,
  );
}

class _CartCubit extends bloc.Cubit<List<int>> {
  _CartCubit() : super(const []);
  void add(int item) => emit([...state, item]);
}

b.Contender blocList() {
  final cubit = _CartCubit();
  return b.Contender(
    _host(
      bloc.BlocProvider<_CartCubit>.value(
        value: cubit,
        child: bloc.BlocBuilder<_CartCubit, List<int>>(
          builder: (_, items) {
            builds++;
            return Text('${items.length}');
          },
        ),
      ),
    ),
    () => cubit.add(1),
    dispose: cubit.close,
  );
}

class _Cart extends rp.Notifier<List<int>> {
  @override
  List<int> build() => const [];
  void add(int item) => state = [...state, item];
}

final _cartProvider = rp.NotifierProvider<_Cart, List<int>>(_Cart.new);

b.Contender riverpodList() {
  final container = rp.ProviderContainer();
  final cart = container.read(_cartProvider.notifier);
  return b.Contender(
    _host(
      rp.UncontrolledProviderScope(
        container: container,
        child: rp.Consumer(
          builder: (_, ref, _) {
            builds++;
            return Text('${ref.watch(_cartProvider).length}');
          },
        ),
      ),
    ),
    () => cart.add(1),
    dispose: container.dispose,
  );
}

class _AddItem {
  const _AddItem(this.item);
  final int item;
}

List<int> _cartReducer(List<int> state, dynamic action) =>
    action is _AddItem ? [...state, action.item] : state;

b.Contender reduxList() {
  final store = redux.Store<List<int>>(_cartReducer, initialState: const []);
  return b.Contender(
    _host(
      fredux.StoreProvider<List<int>>(
        store: store,
        child: fredux.StoreConnector<List<int>, int>(
          converter: (s) => s.state.length,
          builder: (_, length) {
            builds++;
            return Text('$length');
          },
        ),
      ),
    ),
    () => store.dispatch(const _AddItem(1)),
    dispose: store.teardown,
  );
}

// ------------------------------------- Lucia opt-in WatchText (no rebuild)

/// Lucia's opt-in `WatchText`: the change goes straight into the text's
/// render object, no widget rebuilds (so no build counter: the shown text
/// is checked instead, see [shown]).
b.Contender luciaWatchTextCounter() {
  final cell = lucia.Cell(0);
  return b.Contender(
    _host(lucia.WatchText(() => '${cell.state}')),
    () => cell.set(cell.peek + 1),
    dispose: cell.dispose,
  );
}

b.Contender luciaWatchTextList() {
  final cart = lucia.ListCell<int>();
  return b.Contender(
    _host(lucia.WatchText(() => '${cart.length}')),
    () => cart.add(1),
    dispose: cart.dispose,
  );
}

/// Provider's documented way to rebuild only on one field: `Selector`.
class _SelCart extends ChangeNotifier {
  final List<int> items = [];
  void add(int item) {
    items.add(item);
    notifyListeners();
  }
}

b.Contender providerSelectorList() {
  final cart = _SelCart();
  return b.Contender(
    _host(
      provider.ChangeNotifierProvider<_SelCart>.value(
        value: cart,
        child: provider.Selector<_SelCart, int>(
          selector: (_, c) => c.items.length,
          builder: (_, length, _) {
            builds++;
            return Text('$length');
          },
        ),
      ),
    ),
    () => cart.add(1),
  );
}

// ------------------------------------------------------------------ runner

/// One microtask turn between the change and the frame, for every
/// contender: BLoC and Redux deliver a change through an async stream, so
/// without it a frame comes only every second step (measured: 100 builds
/// per 200 steps) and they would be timed on half the rebuilds.
Future<int> _run(WidgetTester tester, b.Contender c) async {
  final timer = Stopwatch()..start();
  for (var i = 0; i < b.steps; i++) {
    c.change();
    await Future<void>.microtask(() {});
    await tester.pump();
  }
  return timer.elapsedMicroseconds;
}

void main() {
  // Contenders whose builds are counted here (the others are the existing
  // ones from watch_rebuild_bench_test.dart, unchanged).
  const counted = {
    'counter bloc',
    'counter riverpod',
    'counter redux',
    'counter signals builder',
    'list signals builder',
    'list bloc',
    'list riverpod',
    'list redux',
    'list provider selector',
  };
  // No-rebuild contenders: after the runs the shown text must equal the
  // number of changes made.
  const shown = {'counter lucia watchtext', 'list lucia watchtext'};
  final all = <String, b.Contender Function()>{
    'counter floor setState': b.plainCounter,
    'counter lucia direct': b.luciaDirectCounter,
    'counter lucia scope': b.luciaScopeCounter,
    'counter lucia watchtext': luciaWatchTextCounter,
    'counter provider watch': b.providerWatchCounter,
    'counter provider consumer': b.providerConsumerCounter,
    'counter getx': b.getxCounter,
    'counter signals': b.signalsCounter,
    'counter signals builder': signalsBuilderCounter,
    'counter mobx': b.mobxCounter,
    'counter bloc': blocCounter,
    'counter riverpod': riverpodCounter,
    'counter redux': reduxCounter,
    'list lucia scope': b.luciaScopeList,
    'list lucia watchtext': luciaWatchTextList,
    'list provider': b.providerList,
    'list provider selector': providerSelectorList,
    'list getx': b.getxList,
    'list signals': b.signalsList,
    'list signals builder': signalsBuilderList,
    'list mobx': b.mobxList,
    'list bloc': blocList,
    'list riverpod': riverpodList,
    'list redux': reduxList,
  };
  final names = all.keys.toList();
  final order = [
    ...names.skip(rot % names.length),
    ...names.take(rot % names.length),
  ];
  testWidgets('rotated', (tester) async {
    final w = b.plainCounter();
    await tester.pumpWidget(w.widget);
    for (var i = 0; i < 30; i++) {
      await _run(tester, w);
    }
    await tester.pumpWidget(const SizedBox());
    for (final name in order) {
      final c = all[name]!();
      await tester.pumpWidget(c.widget);
      final warm = Stopwatch()..start();
      var runs = 0;
      while (runs < 20 || warm.elapsedMilliseconds < 500) {
        await _run(tester, c);
        runs++;
      }
      final t = <int>[];
      for (var i = 0; i < 5; i++) {
        builds = 0;
        t.add(await _run(tester, c));
        if (counted.contains(name)) {
          expect(builds, b.steps, reason: '$name rebuilt $builds times');
        }
      }
      if (shown.contains(name)) {
        final p = tester.renderObject<RenderParagraph>(find.byType(RichText));
        expect(p.text.toPlainText(), '${(runs + 5) * b.steps}');
      }
      t.sort();
      // ignore: avoid_print
      print('ROT $name ${(t[2] / b.steps).toStringAsFixed(2)}');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      c.dispose?.call();
    }
  }, timeout: const Timeout(Duration(minutes: 15)));
}
