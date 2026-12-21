// Granular-rebuild benchmark: a large screen where only a small part changes.
//
// Scenarios (every library uses its own documented best practice for
// "rebuild only what changed"; the doc section followed is in a comment at
// each builder):
//   S1  1,000 todo rows; toggle ONE row's done flag.
//   S2  same list + a header showing a derived "N done" count; toggle one row.
//   S3  profile form, 20 fields held by one store object; change one field.
//
// Viewport: a tall 800x20,100 test surface with itemExtent 20, so all
// 1,000 rows are built and mounted at once (the worst case for a library
// that rebuilds too much). Rebuild counts are deterministic:
//   dirty   = elements the framework rebuilt (debugOnRebuildDirtyWidget)
//   rowB    = times a row's user build/builder function ran
// Timing: µs per "change + pump", 5 runs of 100 steps after a 30-step
// warm-up; min and median of the runs. Run one library per process with
// tool/granular_run.sh (the machine-wide bench lock is taken there).
//
// Run: flutter test test/granular_rebuild_bench_test.dart [--plain-name X]
import 'package:bloc/bloc.dart' as bloc;
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart' as fbloc;
import 'package:flutter_lucia/flutter_lucia.dart' as lucia;
import 'package:flutter_mobx/flutter_mobx.dart' as mobx_flutter;
import 'package:flutter_redux/flutter_redux.dart' as fredux;
import 'package:flutter_riverpod/flutter_riverpod.dart' as rp;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' as getx;
import 'package:mobx/mobx.dart' as mobx;
import 'package:provider/provider.dart' as provider;
import 'package:redux/redux.dart' as redux;
import 'package:signals_flutter/signals_flutter.dart' as signals;

const int n = 1000;
const int fields = 20;
const int _runs = int.fromEnvironment('RUNS', defaultValue: 5);
const int _steps = int.fromEnvironment('STEPS', defaultValue: 100);
int _nextId = n;
int rowB = 0;

final class Contender {
  Contender(this.widget, this.change, {this.dispose});
  final Widget widget;

  /// Makes the one change (toggle row k / edit field k).
  final void Function(int k) change;
  final void Function()? dispose;
}

Widget _host(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

String _row(int i, bool done) => '$i:${done ? 'x' : '-'}';

/// Header (optional) + all-rows-built list.
Widget _screen(Widget? header, Widget Function(int i) row) => _host(
  Column(
    children: [
      ?header,
      Expanded(
        child: ListView(
          itemExtent: 20,
          children: [for (var i = 0; i < n; i++) row(i)],
        ),
      ),
    ],
  ),
);

Widget _form(Widget Function(int i) field) => _host(
  ListView(
    itemExtent: 20,
    children: [for (var i = 0; i < fields; i++) field(i)],
  ),
);

// ------------------------------------------------------------- Lucia
// Lucia idiom: one small store per row, Watch reads it; Derived for the count.
Contender luciaList(bool header) {
  final rows = [for (var i = 0; i < n; i++) lucia.Cell(false)];
  final count = lucia.Derived(() => rows.where((c) => c.state).length);
  return Contender(
    _screen(
      header ? lucia.Watch((_) => Text('${count.state} done')) : null,
      (i) => lucia.Watch((_) {
        rowB++;
        return Text(_row(i, rows[i].state));
      }),
    ),
    (k) => rows[k].set(!rows[k].peek),
  );
}

// Lucia, one ListCell + select (the FR-10 slice idiom), for comparison with
// Provider/Riverpod/BLoC selectors.
Contender luciaSelectList(bool header) {
  final list = lucia.ListCell<bool>(List.filled(n, false));
  return Contender(
    _screen(
      header
          ? lucia.Watch(
              (_) => Text(
                '${list.select((l) => l.where((d) => d).length)} done',
              ),
            )
          : null,
      (i) => lucia.Watch((_) {
        rowB++;
        return Text(_row(i, list.select((l) => l[i])));
      }),
    ),
    (k) => list[k] = !list[k],
  );
}

Contender luciaForm() {
  final profile = lucia.Cell(List.filled(fields, 'a'));
  return Contender(
    _form(
      (i) => lucia.Watch((_) {
        rowB++;
        return Text('$i:${profile.select((p) => p[i])}');
      }),
    ),
    (k) => profile.set([...profile.peek]..[k] = '${profile.peek[k]}b'),
  );
}

// ------------------------------------------------------------- GetX
// https://github.com/jonataslaw/getx#reactive-state-manager : an Rx per
// field/item and one small Obx per widget that reads it.
Contender getxList(bool header) {
  final rows = [for (var i = 0; i < n; i++) getx.RxBool(false)];
  return Contender(
    _screen(
      header
          ? getx.Obx(
              () => Text('${rows.where((r) => r.value).length} done'),
            )
          : null,
      (i) => getx.Obx(() {
        rowB++;
        return Text(_row(i, rows[i].value));
      }),
    ),
    (k) => rows[k].value = !rows[k].value,
    dispose: () {
      for (final r in rows) {
        r.close();
      }
    },
  );
}

Contender getxForm() {
  final f = [for (var i = 0; i < fields; i++) getx.RxString('a')];
  return Contender(
    _form(
      (i) => getx.Obx(() {
        rowB++;
        return Text('$i:${f[i].value}');
      }),
    ),
    (k) => f[k].value = '${f[k].value}b',
    dispose: () {
      for (final r in f) {
        r.close();
      }
    },
  );
}

// ------------------------------------------------------------- Provider
// https://pub.dev/documentation/provider/latest/provider/ReadContext.html
// and SelectContext.select: context.select to listen to one slice only.
class _Todos extends ChangeNotifier {
  final List<bool> done = List.filled(n, false);
  int get doneCount => done.where((d) => d).length;
  void toggle(int k) {
    done[k] = !done[k];
    notifyListeners();
  }
}

class _PRow extends StatelessWidget {
  const _PRow(this.i);
  final int i;
  @override
  Widget build(BuildContext context) {
    rowB++;
    return Text(_row(i, context.select<_Todos, bool>((t) => t.done[i])));
  }
}

class _PHeader extends StatelessWidget {
  const _PHeader();
  @override
  Widget build(BuildContext context) =>
      Text('${context.select<_Todos, int>((t) => t.doneCount)} done');
}

Contender providerList(bool header) {
  final todos = _Todos();
  return Contender(
    provider.ChangeNotifierProvider<_Todos>.value(
      value: todos,
      child: _screen(header ? const _PHeader() : null, (i) => _PRow(i)),
    ),
    todos.toggle,
  );
}

class _Profile extends ChangeNotifier {
  final List<String> f = List.filled(fields, 'a');
  void edit(int k) {
    f[k] = '${f[k]}b';
    notifyListeners();
  }
}

class _PField extends StatelessWidget {
  const _PField(this.i);
  final int i;
  @override
  Widget build(BuildContext context) {
    rowB++;
    return Text('$i:${context.select<_Profile, String>((p) => p.f[i])}');
  }
}

Contender providerForm() {
  final p = _Profile();
  return Contender(
    provider.ChangeNotifierProvider<_Profile>.value(
      value: p,
      child: _form((i) => _PField(i)),
    ),
    p.edit,
  );
}

// ------------------------------------------------------------- Riverpod
// https://riverpod.dev/docs/concepts2/providers (select) and
// https://riverpod.dev/docs/essentials/combining_requests : ref.watch(
// provider.select(...)) per widget; a derived Provider for the count.
class _TodosN extends rp.Notifier<List<bool>> {
  @override
  List<bool> build() => List.filled(n, false);
  void toggle(int k) => state = [...state]..[k] = !state[k];
}

final _todosP = rp.NotifierProvider<_TodosN, List<bool>>(_TodosN.new);
final _doneCountP = rp.Provider<int>(
  (ref) => ref.watch(_todosP).where((d) => d).length,
);

class _RRow extends rp.ConsumerWidget {
  const _RRow(this.i);
  final int i;
  @override
  Widget build(BuildContext context, rp.WidgetRef ref) {
    rowB++;
    return Text(_row(i, ref.watch(_todosP.select((l) => l[i]))));
  }
}

class _RHeader extends rp.ConsumerWidget {
  const _RHeader();
  @override
  Widget build(BuildContext context, rp.WidgetRef ref) =>
      Text('${ref.watch(_doneCountP)} done');
}

Contender riverpodList(bool header) {
  final c = rp.ProviderContainer();
  return Contender(
    rp.UncontrolledProviderScope(
      container: c,
      child: _screen(header ? const _RHeader() : null, (i) => _RRow(i)),
    ),
    (k) => c.read(_todosP.notifier).toggle(k),
    dispose: c.dispose,
  );
}

class _ProfileN extends rp.Notifier<List<String>> {
  @override
  List<String> build() => List.filled(fields, 'a');
  void edit(int k) => state = [...state]..[k] = '${state[k]}b';
}

final _profileP = rp.NotifierProvider<_ProfileN, List<String>>(_ProfileN.new);

class _RField extends rp.ConsumerWidget {
  const _RField(this.i);
  final int i;
  @override
  Widget build(BuildContext context, rp.WidgetRef ref) {
    rowB++;
    return Text('$i:${ref.watch(_profileP.select((p) => p[i]))}');
  }
}

Contender riverpodForm() {
  final c = rp.ProviderContainer();
  return Contender(
    rp.UncontrolledProviderScope(
      container: c,
      child: _form((i) => _RField(i)),
    ),
    (k) => c.read(_profileP.notifier).edit(k),
    dispose: c.dispose,
  );
}

// ------------------------------------------------------------- BLoC
// https://bloclibrary.dev/flutter-bloc-concepts/#blocselector : BlocSelector
// rebuilds only when the selected value changes.
class _TodosCubit extends bloc.Cubit<List<bool>> {
  _TodosCubit() : super(List.filled(n, false));
  void toggle(int k) => emit([...state]..[k] = !state[k]);
}

Contender blocList(bool header) {
  final cubit = _TodosCubit();
  return Contender(
    fbloc.BlocProvider<_TodosCubit>.value(
      value: cubit,
      child: _screen(
        header
            ? fbloc.BlocSelector<_TodosCubit, List<bool>, int>(
                selector: (l) => l.where((d) => d).length,
                builder: (_, c) => Text('$c done'),
              )
            : null,
        (i) => fbloc.BlocSelector<_TodosCubit, List<bool>, bool>(
          selector: (l) => l[i],
          builder: (_, d) {
            rowB++;
            return Text(_row(i, d));
          },
        ),
      ),
    ),
    cubit.toggle,
    dispose: cubit.close,
  );
}

class _ProfileCubit extends bloc.Cubit<List<String>> {
  _ProfileCubit() : super(List.filled(fields, 'a'));
  void edit(int k) => emit([...state]..[k] = '${state[k]}b');
}

Contender blocForm() {
  final cubit = _ProfileCubit();
  return Contender(
    fbloc.BlocProvider<_ProfileCubit>.value(
      value: cubit,
      child: _form(
        (i) => fbloc.BlocSelector<_ProfileCubit, List<String>, String>(
          selector: (p) => p[i],
          builder: (_, v) {
            rowB++;
            return Text('$i:$v');
          },
        ),
      ),
    ),
    cubit.edit,
    dispose: cubit.close,
  );
}

// ------------------------------------------------------------- MobX
// https://mobx.netlify.app/api/observer and /api/computed : an Observable per
// item, one Observer per widget, Computed for the derived count.
Contender mobxList(bool header) {
  final rows = [for (var i = 0; i < n; i++) mobx.Observable(false)];
  final count = mobx.Computed(() => rows.where((r) => r.value).length);
  final toggle = mobx.Action((int k) => rows[k].value = !rows[k].value);
  return Contender(
    _screen(
      header
          ? mobx_flutter.Observer(builder: (_) => Text('${count.value} done'))
          : null,
      (i) => mobx_flutter.Observer(
        builder: (_) {
          rowB++;
          return Text(_row(i, rows[i].value));
        },
      ),
    ),
    (k) => toggle([k]),
  );
}

Contender mobxForm() {
  final f = [for (var i = 0; i < fields; i++) mobx.Observable('a')];
  final edit = mobx.Action((int k) => f[k].value = '${f[k].value}b');
  return Contender(
    _form(
      (i) => mobx_flutter.Observer(
        builder: (_) {
          rowB++;
          return Text('$i:${f[i].value}');
        },
      ),
    ),
    (k) => edit([k]),
  );
}

// ------------------------------------------------------------- signals
// https://dartsignals.dev/core/signal and /core/computed : a signal per item,
// Watch per widget, computed for the count.
Contender signalsList(bool header) {
  final rows = [for (var i = 0; i < n; i++) signals.signal(false)];
  final count = signals.computed(() => rows.where((r) => r.value).length);
  return Contender(
    _screen(
      header ? signals.Watch((_) => Text('${count.value} done')) : null,
      (i) => signals.Watch((_) {
        rowB++;
        return Text(_row(i, rows[i].value));
      }),
    ),
    (k) => rows[k].value = !rows[k].value,
    dispose: () {
      for (final r in rows) {
        r.dispose();
      }
      count.dispose();
    },
  );
}

Contender signalsForm() {
  final f = [for (var i = 0; i < fields; i++) signals.signal('a')];
  return Contender(
    _form(
      (i) => signals.Watch((_) {
        rowB++;
        return Text('$i:${f[i].value}');
      }),
    ),
    (k) => f[k].value = '${f[k].value}b',
    dispose: () {
      for (final s in f) {
        s.dispose();
      }
    },
  );
}

// ------------------------------------------------------------- Redux
// https://pub.dev/packages/flutter_redux : StoreConnector with a converter
// per widget and `distinct: true`, so it rebuilds only when its converted
// value changes.
class _Toggle {
  const _Toggle(this.k);
  final int k;
}

List<bool> _todosReducer(List<bool> s, dynamic a) =>
    a is _Toggle ? ([...s]..[a.k] = !s[a.k]) : s;

Contender reduxList(bool header) {
  final store = redux.Store<List<bool>>(
    _todosReducer,
    initialState: List.filled(n, false),
  );
  return Contender(
    fredux.StoreProvider<List<bool>>(
      store: store,
      child: _screen(
        header
            ? fredux.StoreConnector<List<bool>, int>(
                distinct: true,
                converter: (s) => s.state.where((d) => d).length,
                builder: (_, c) => Text('$c done'),
              )
            : null,
        (i) => fredux.StoreConnector<List<bool>, bool>(
          distinct: true,
          converter: (s) => s.state[i],
          builder: (_, d) {
            rowB++;
            return Text(_row(i, d));
          },
        ),
      ),
    ),
    (k) => store.dispatch(_Toggle(k)),
  );
}

List<String> _profileReducer(List<String> s, dynamic a) =>
    a is _Toggle ? ([...s]..[a.k] = '${s[a.k]}b') : s;

Contender reduxForm() {
  final store = redux.Store<List<String>>(
    _profileReducer,
    initialState: List.filled(fields, 'a'),
  );
  return Contender(
    fredux.StoreProvider<List<String>>(
      store: store,
      child: _form(
        (i) => fredux.StoreConnector<List<String>, String>(
          distinct: true,
          converter: (s) => s.state[i],
          builder: (_, v) {
            rowB++;
            return Text('$i:$v');
          },
        ),
      ),
    ),
    (k) => store.dispatch(_Toggle(k)),
  );
}

// =============================================================== S4
// A derived value over 1,000 sources: total = sum of 1,000 item prices; the
// header shows it; change one price. The screen is just the header, so the
// time is the change -> recompute -> rebuild path.
Widget _total(Widget header) => _host(header);

// Lucia: Cell per item + Derived (docs: "Derived values", FR-12).
Contender luciaTotal() {
  final items = [for (var i = 0; i < n; i++) lucia.Cell(1)];
  final total = lucia.Derived(() => items.fold(0, (s, c) => s + c.state));
  return Contender(
    _total(
      lucia.Watch((_) {
        rowB++;
        return Text('${total.state}');
      }),
    ),
    (k) => items[k].set(items[k].peek + 1),
  );
}

// GetX: Rx per item, Obx computes the sum inline (GetX has no computed type;
// https://github.com/jonataslaw/getx#reactive-state-manager).
Contender getxTotal() {
  final items = [for (var i = 0; i < n; i++) getx.RxInt(1)];
  return Contender(
    _total(
      getx.Obx(() {
        rowB++;
        return Text('${items.fold(0, (s, r) => s + r.value)}');
      }),
    ),
    (k) => items[k].value++,
    dispose: () {
      for (final r in items) {
        r.close();
      }
    },
  );
}

// Provider: one ChangeNotifier holding the prices, context.select on the
// total (provider has no per-item sources; its documented derived-value
// idiom is a getter on the model + context.select).
class _Prices extends ChangeNotifier {
  final List<int> p = List.filled(n, 1);
  int get total => p.fold(0, (s, v) => s + v);
  void bump(int k) {
    p[k]++;
    notifyListeners();
  }
}

class _PTotal extends StatelessWidget {
  const _PTotal();
  @override
  Widget build(BuildContext context) {
    rowB++;
    return Text('${context.select<_Prices, int>((t) => t.total)}');
  }
}

Contender providerTotal() {
  final m = _Prices();
  return Contender(
    provider.ChangeNotifierProvider<_Prices>.value(
      value: m,
      child: _total(const _PTotal()),
    ),
    m.bump,
  );
}

// Riverpod: a family of per-item providers and a derived Provider that
// watches all of them (https://riverpod.dev/docs/essentials/combining_requests).
class _ItemN extends rp.Notifier<int> {
  _ItemN(this.id);
  final int id;
  @override
  int build() => 1;
  void bump() => state++;
}

final _itemP = rp.NotifierProvider.family<_ItemN, int, int>(_ItemN.new);
final _totalP = rp.Provider<int>((ref) {
  var sum = 0;
  for (var i = 0; i < n; i++) {
    sum += ref.watch(_itemP(i));
  }
  return sum;
});

class _RTotal extends rp.ConsumerWidget {
  const _RTotal();
  @override
  Widget build(BuildContext context, rp.WidgetRef ref) {
    rowB++;
    return Text('${ref.watch(_totalP)}');
  }
}

Contender riverpodTotal() {
  final c = rp.ProviderContainer();
  return Contender(
    rp.UncontrolledProviderScope(container: c, child: _total(const _RTotal())),
    (k) => c.read(_itemP(k).notifier).bump(),
    dispose: c.dispose,
  );
}

// BLoC: one Cubit with the list, BlocSelector computing the total
// (https://bloclibrary.dev/flutter-bloc-concepts/#blocselector).
class _PricesCubit extends bloc.Cubit<List<int>> {
  _PricesCubit() : super(List.filled(n, 1));
  void bump(int k) => emit([...state]..[k] += 1);
}

Contender blocTotal() {
  final cubit = _PricesCubit();
  return Contender(
    fbloc.BlocProvider<_PricesCubit>.value(
      value: cubit,
      child: _total(
        fbloc.BlocSelector<_PricesCubit, List<int>, int>(
          selector: (l) => l.fold(0, (s, v) => s + v),
          builder: (_, t) {
            rowB++;
            return Text('$t');
          },
        ),
      ),
    ),
    cubit.bump,
    dispose: cubit.close,
  );
}

// MobX: Observable per item + Computed (https://mobx.netlify.app/api/computed).
Contender mobxTotal() {
  final items = [for (var i = 0; i < n; i++) mobx.Observable(1)];
  final total = mobx.Computed(() => items.fold(0, (s, o) => s + o.value));
  final bump = mobx.Action((int k) => items[k].value++);
  return Contender(
    _total(
      mobx_flutter.Observer(
        builder: (_) {
          rowB++;
          return Text('${total.value}');
        },
      ),
    ),
    (k) => bump([k]),
  );
}

// signals: signal per item + computed (https://dartsignals.dev/core/computed).
Contender signalsTotal() {
  final items = [for (var i = 0; i < n; i++) signals.signal(1)];
  final total = signals.computed(() => items.fold(0, (s, o) => s + o.value));
  return Contender(
    _total(
      signals.Watch((_) {
        rowB++;
        return Text('${total.value}');
      }),
    ),
    (k) => items[k].value++,
    dispose: () {
      for (final r in items) {
        r.dispose();
      }
      total.dispose();
    },
  );
}

// Redux: one store, StoreConnector with a summing converter, distinct.
class _Bump {
  const _Bump(this.k);
  final int k;
}

List<int> _pricesReducer(List<int> s, dynamic a) =>
    a is _Bump ? ([...s]..[a.k] += 1) : s;

Contender reduxTotal() {
  final store = redux.Store<List<int>>(
    _pricesReducer,
    initialState: List.filled(n, 1),
  );
  return Contender(
    fredux.StoreProvider<List<int>>(
      store: store,
      child: _total(
        fredux.StoreConnector<List<int>, int>(
          distinct: true,
          converter: (s) => s.state.fold(0, (a, v) => a + v),
          builder: (_, t) {
            rowB++;
            return Text('$t');
          },
        ),
      ),
    ),
    (k) => store.dispatch(_Bump(k)),
  );
}

// =============================================================== S5
// Structural change of a 1,000-item list. Mode 'ends': insert one at index 0
// and remove the last (one change). Mode 'move': move item 500 to index 10.
// The list widget rebuilds from the ids with ValueKey items (the documented
// way to keep element identity in a changing list).
final class _Item extends StatelessWidget {
  _Item(int id) : super(key: ValueKey(id)) {
    _id = id;
  }
  late final int _id;
  @override
  Widget build(BuildContext context) {
    rowB++;
    return Text('$_id');
  }
}

Widget _idList(List<int> ids) => ListView(
  itemExtent: 20,
  children: [for (final id in ids) _Item(id)],
);

List<int> _ends(List<int> l) => [++_nextId, ...l.sublist(0, l.length - 1)];
List<int> _move(List<int> l) {
  final c = [...l];
  c.insert(10, c.removeAt(500));
  return c;
}

List<int> _initIds() => [for (var i = 0; i < n; i++) i];

Contender luciaIds(bool ends) {
  final ids = lucia.ListCell<int>(_initIds());
  return Contender(
    _host(lucia.Watch((_) => _idList(ids.state))),
    (k) {
      if (ends) {
        ids.insert(0, ++_nextId);
        ids.removeLast();
      } else {
        ids.insert(10, ids.removeAt(500));
      }
    },
  );
}

Contender getxIds(bool ends) {
  final ids = getx.RxList<int>(_initIds());
  return Contender(
    _host(getx.Obx(() => _idList(ids))),
    (k) {
      if (ends) {
        ids.insert(0, ++_nextId);
        ids.removeLast();
      } else {
        ids.insert(10, ids.removeAt(500));
      }
    },
    dispose: ids.close,
  );
}

class _Ids extends ChangeNotifier {
  List<int> ids = _initIds();
  void apply(List<int> Function(List<int>) f) {
    ids = f(ids);
    notifyListeners();
  }
}

Contender providerIds(bool ends) {
  final m = _Ids();
  return Contender(
    provider.ChangeNotifierProvider<_Ids>.value(
      value: m,
      child: _host(
        provider.Consumer<_Ids>(builder: (_, m, _) => _idList(m.ids)),
      ),
    ),
    (k) => m.apply(ends ? _ends : _move),
  );
}

class _IdsN extends rp.Notifier<List<int>> {
  @override
  List<int> build() => _initIds();
  void apply(List<int> Function(List<int>) f) => state = f(state);
}

final _idsP = rp.NotifierProvider<_IdsN, List<int>>(_IdsN.new);

class _RIds extends rp.ConsumerWidget {
  const _RIds();
  @override
  Widget build(BuildContext context, rp.WidgetRef ref) =>
      _idList(ref.watch(_idsP));
}

Contender riverpodIds(bool ends) {
  final c = rp.ProviderContainer();
  return Contender(
    rp.UncontrolledProviderScope(container: c, child: _host(const _RIds())),
    (k) => c.read(_idsP.notifier).apply(ends ? _ends : _move),
    dispose: c.dispose,
  );
}

class _IdsCubit extends bloc.Cubit<List<int>> {
  _IdsCubit() : super(_initIds());
  void apply(List<int> Function(List<int>) f) => emit(f(state));
}

Contender blocIds(bool ends) {
  final cubit = _IdsCubit();
  return Contender(
    fbloc.BlocProvider<_IdsCubit>.value(
      value: cubit,
      child: _host(
        fbloc.BlocBuilder<_IdsCubit, List<int>>(builder: (_, l) => _idList(l)),
      ),
    ),
    (k) => cubit.apply(ends ? _ends : _move),
    dispose: cubit.close,
  );
}

Contender mobxIds(bool ends) {
  final ids = mobx.ObservableList<int>.of(_initIds());
  final act = mobx.Action(() {
    if (ends) {
      ids.insert(0, ++_nextId);
      ids.removeLast();
    } else {
      ids.insert(10, ids.removeAt(500));
    }
  });
  return Contender(
    _host(mobx_flutter.Observer(builder: (_) => _idList(ids.toList()))),
    (k) => act(),
  );
}

Contender signalsIds(bool ends) {
  final ids = signals.listSignal<int>(_initIds());
  return Contender(
    _host(signals.Watch((_) => _idList(ids.toList()))),
    (k) {
      if (ends) {
        ids.insert(0, ++_nextId);
        ids.removeLast();
      } else {
        ids.insert(10, ids.removeAt(500));
      }
    },
    dispose: ids.dispose,
  );
}

Contender reduxIds(bool ends) {
  final store = redux.Store<List<int>>(
    (s, a) => a is _Apply ? a.f(s) : s,
    initialState: _initIds(),
  );
  return Contender(
    fredux.StoreProvider<List<int>>(
      store: store,
      child: _host(
        fredux.StoreConnector<List<int>, List<int>>(
          distinct: true,
          converter: (s) => s.state,
          builder: (_, l) => _idList(l),
        ),
      ),
    ),
    (k) => store.dispatch(_Apply(ends ? _ends : _move)),
  );
}

class _Apply {
  const _Apply(this.f);
  final List<int> Function(List<int>) f;
}

// ------------------------------------------------------------- runner
/// Lets stream-based libraries (BLoC, Redux) deliver their event before the
/// frame, so every library's change is rebuilt by the pump that follows it.
Future<void> _settle() async {
  await Future<void>.value();
  await Future<void>.value();
}

double _median(List<double> v) {
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

void main() {
  final scenarios = <String, Map<String, Contender Function()>>{
    'S1 1000 rows, toggle one': {
      'lucia (Cell per row)': () => luciaList(false),
      'lucia (ListCell+select)': () => luciaSelectList(false),
      'getx': () => getxList(false),
      'provider': () => providerList(false),
      'riverpod': () => riverpodList(false),
      'bloc': () => blocList(false),
      'mobx': () => mobxList(false),
      'signals': () => signalsList(false),
      'redux': () => reduxList(false),
    },
    'S2 1000 rows + derived header': {
      'lucia (Cell per row)': () => luciaList(true),
      'lucia (ListCell+select)': () => luciaSelectList(true),
      'getx': () => getxList(true),
      'provider': () => providerList(true),
      'riverpod': () => riverpodList(true),
      'bloc': () => blocList(true),
      'mobx': () => mobxList(true),
      'signals': () => signalsList(true),
      'redux': () => reduxList(true),
    },
    'S3 20-field form, edit one': {
      'lucia': luciaForm,
      'getx': getxForm,
      'provider': providerForm,
      'riverpod': riverpodForm,
      'bloc': blocForm,
      'mobx': mobxForm,
      'signals': signalsForm,
      'redux': reduxForm,
    },
    'S4 derived over 1000 sources': {
      'lucia': luciaTotal,
      'getx': getxTotal,
      'provider': providerTotal,
      'riverpod': riverpodTotal,
      'bloc': blocTotal,
      'mobx': mobxTotal,
      'signals': signalsTotal,
      'redux': reduxTotal,
    },
    'S5a list insert at 0 + remove last': {
      'lucia': () => luciaIds(true),
      'getx': () => getxIds(true),
      'provider': () => providerIds(true),
      'riverpod': () => riverpodIds(true),
      'bloc': () => blocIds(true),
      'mobx': () => mobxIds(true),
      'signals': () => signalsIds(true),
      'redux': () => reduxIds(true),
    },
    'S5b list reorder one item': {
      'lucia': () => luciaIds(false),
      'getx': () => getxIds(false),
      'provider': () => providerIds(false),
      'riverpod': () => riverpodIds(false),
      'bloc': () => blocIds(false),
      'mobx': () => mobxIds(false),
      'signals': () => signalsIds(false),
      'redux': () => reduxIds(false),
    },
  };

  for (final MapEntry(key: sc, value: libs) in scenarios.entries) {
    for (final MapEntry(key: lib, value: make) in libs.entries) {
      testWidgets('$sc | $lib', (tester) async {
        tester.view.physicalSize = const Size(800, 20100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final c = make();
        await tester.pumpWidget(c.widget);
        final form = sc.startsWith('S3');
        final small = sc.startsWith('S4');
        final mounted = find.byType(Text).evaluate().length;
        expect(
          mounted,
          small ? 1 : (form ? fields : n + (sc.startsWith('S2') ? 1 : 0)),
        );
        for (var i = 0; i < 30; i++) {
          c.change(7);
          await _settle();
          await tester.pump();
        }
        // Deterministic counts for one change.
        var dirty = 0;
        debugOnRebuildDirtyWidget = (_, _) => dirty++;
        rowB = 0;
        c.change(3);
        await _settle();
        await tester.pump();
        debugOnRebuildDirtyWidget = null;
        final rows = rowB;
        // Timing.
        // S5 rebuilds 1,000 items per step (~40 ms), so it uses 1/10 steps.
        final steps = sc.startsWith('S5') ? _steps ~/ 10 : _steps;
        final runs = <double>[];
        final chg = <double>[];
        final tc = Stopwatch();
        for (var r = 0; r < _runs; r++) {
          tc.reset();
          final t = Stopwatch()..start();
          for (var i = 0; i < steps; i++) {
            tc.start();
            c.change(i % 10);
            tc.stop();
            await _settle();
            await tester.pump();
          }
          runs.add(t.elapsedMicroseconds / steps);
          chg.add(tc.elapsedMicroseconds / steps);
        }
        // ignore: avoid_print
        print(
          'GRAN $sc | $lib | dirty=$dirty rowBuilds=$rows '
          'min=${([...runs]..sort()).first.toStringAsFixed(0)}us '
          'median=${_median(runs).toStringAsFixed(0)}us '
          'change-only min=${([...chg]..sort()).first.toStringAsFixed(1)}us '
          'median=${_median(chg).toStringAsFixed(1)}us',
        );
        await tester.pumpWidget(const SizedBox());
        c.dispose?.call();
      });
    }
  }
}
