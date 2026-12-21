import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:lucia/lucia.dart';
import 'package:mobx/mobx.dart' as mobx show Observable, reaction, runInAction;
import 'package:redux/redux.dart' as redux;
import 'package:riverpod/riverpod.dart';
import 'package:signals_core/signals_core.dart' as sig;

/// Holders in the timing test.
const opsHolders = 10000;

/// Listener calls seen so far, by every library's listener.
int calls = 0;

void tick0() => calls++;
void tick1(Object? _) => calls++;
void tick2(Object? _, Object? _) => calls++;

/// Sum of every value a listener read, printed by the harness so the
/// compiler must keep every library's stored value (a real screen reads it).
int sink = 0;

/// The listener of every library reads the new value, like a screen would.
void see1(int v) {
  sink = (sink + v) & 0x3fffffff; // stays a small int (no boxed number on JS)
  calls++;
}

void see2(int? _, int v) {
  sink = (sink + v) & 0x3fffffff; // stays a small int (no boxed number on JS)
  calls++;
}

/// Lets every pending microtask and stream event run. Defaults to a timer
/// hop; the web harness swaps in a MessageChannel hop (a browser clamps
/// nested setTimeout(0) to ~4-5 ms, which would swamp every cell).
Future<void> Function() yieldTurn = () => Future<void>.delayed(Duration.zero);

/// A population of holders of one library.
abstract class Holders {
  /// Creates [count] holders of an int (0), each with one listener attached.
  void create(int count);

  /// Sets holder [i] to [v] (always a new value, so every library notifies).
  void set(int i, int v);

  /// Lets listeners that are delivered asynchronously (streams) run.
  Future<void> flush() => yieldTurn();

  /// Removes the listeners and disposes every holder.
  Future<void> dispose();

  /// Listener calls made by [create] itself (signals' effect runs once).
  int initialCalls(int count) => 0;

  /// How many harness lists of [count] slots this class keeps to hold the
  /// population (subtracted from the memory figure: it is not library cost).
  int get harnessLists;
}

// ---- Lucia ----
class LuciaHolders extends Holders {
  late List<Cell<int>> _cells;
  @override
  int get harnessLists => 1;
  @override
  void create(int count) {
    _cells = List.generate(
      count,
      (_) {
        final c = Cell<int>(0);
        c.addListener(() => see1(c.value));
        return c;
      },
      growable: false,
    );
  }

  @override
  void set(int i, int v) => _cells[i].set(v);
  @override
  Future<void> dispose() async {
    for (final c in _cells) {
      c.dispose();
    }
  }
}

// ---- Lucia, opt-in lean cell ----
class LuciaLeanHolders extends Holders {
  late List<LeanIntCell> _cells;
  @override
  int get harnessLists => 1;
  @override
  void create(int count) {
    _cells = List.generate(
      count,
      (_) {
        final c = LeanIntCell(0);
        c.addListener(() => see1(c.value));
        return c;
      },
      growable: false,
    );
  }

  @override
  void set(int i, int v) => _cells[i].set(v);
  @override
  Future<void> dispose() async {
    for (final c in _cells) {
      c.dispose();
    }
  }
}

// ---- Riverpod ----
class _ScaleCounter extends Notifier<int> {
  @override
  int build() => 0;
  void set(int v) => state = v;
}

class RiverpodHolders extends Holders {
  late ProviderContainer _container;
  late List<_ScaleCounter> _notifiers;
  late List<ProviderSubscription<int>> _subs;
  @override
  int get harnessLists => 2;
  @override
  void create(int count) {
    _container = ProviderContainer();
    final providers = List.generate(
      count,
      (_) => NotifierProvider<_ScaleCounter, int>(_ScaleCounter.new),
      growable: false,
    );
    _subs = List.generate(
      count,
      (i) => _container.listen<int>(providers[i], see2),
      growable: false,
    );
    _notifiers = List.generate(
      count,
      (i) => _container.read(providers[i].notifier),
      growable: false,
    );
  }

  @override
  void set(int i, int v) => _notifiers[i].set(v);
  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      s.close();
    }
    _container.dispose();
  }
}

// ---- BLoC / Cubit ----
class _ScaleCubit extends Cubit<int> {
  _ScaleCubit() : super(0);
  void set(int v) => emit(v);
}

class BlocHolders extends Holders {
  late List<_ScaleCubit> _cubits;
  late List<StreamSubscription<int>> _subs;
  @override
  int get harnessLists => 2;
  @override
  void create(int count) {
    _cubits = List.generate(count, (_) => _ScaleCubit(), growable: false);
    _subs = List.generate(
      count,
      (i) => _cubits[i].stream.listen(see1),
      growable: false,
    );
  }

  @override
  void set(int i, int v) => _cubits[i].set(v);
  @override
  Future<void> dispose() async {
    final pending = <Future<void>>[];
    for (var i = 0; i < _cubits.length; i++) {
      pending
        ..add(_subs[i].cancel())
        ..add(_cubits[i].close());
    }
    await Future.wait(pending);
  }
}

// ---- MobX ----
class MobxHolders extends Holders {
  late List<mobx.Observable<int>> _obs;
  late List<void Function()> _stops;
  @override
  int get harnessLists => 2;
  @override
  void create(int count) {
    _obs = List.generate(count, (_) => mobx.Observable(0), growable: false);
    _stops = List.generate(count, (i) {
      final o = _obs[i];
      return mobx.reaction<int>((_) => o.value, see1);
    }, growable: false);
  }

  @override
  void set(int i, int v) {
    final o = _obs[i];
    mobx.runInAction(() => o.value = v);
  }

  @override
  Future<void> dispose() async {
    for (final stop in _stops) {
      stop();
    }
  }
}

// ---- signals ----
class SignalsHolders extends Holders {
  late List<sig.Signal<int>> _signals;
  late List<void Function()> _stops;
  @override
  int get harnessLists => 2;
  @override
  int initialCalls(int count) => count; // an effect runs once when created
  @override
  void create(int count) {
    _signals = List.generate(count, (_) => sig.signal(0), growable: false);
    _stops = List.generate(count, (i) {
      final s = _signals[i];
      return sig.effect(() {
        see1(s.value);
      });
    }, growable: false);
  }

  @override
  void set(int i, int v) => _signals[i].value = v;
  @override
  Future<void> dispose() async {
    for (var i = 0; i < _signals.length; i++) {
      _stops[i]();
      _signals[i].dispose();
    }
  }
}

// ---- Redux ----
int _reducer(int _, dynamic action) => action as int;

class ReduxHolders extends Holders {
  late List<redux.Store<int>> _stores;
  late List<StreamSubscription<int>> _subs;
  @override
  int get harnessLists => 2;
  @override
  void create(int count) {
    _stores = List.generate(
      count,
      (_) => redux.Store<int>(_reducer, initialState: 0, syncStream: true),
      growable: false,
    );
    _subs = List.generate(
      count,
      (i) => _stores[i].onChange.listen(see1),
      growable: false,
    );
  }

  @override
  void set(int i, int v) => _stores[i].dispatch(v);
  @override
  Future<void> dispose() async {
    final pending = <Future<void>>[];
    for (var i = 0; i < _stores.length; i++) {
      pending
        ..add(_subs[i].cancel())
        ..add(_stores[i].teardown());
    }
    await Future.wait(pending);
  }
}


final pureRow = <String, Holders Function()>{
  'Lucia': LuciaHolders.new,
  'LuciaLean': LuciaLeanHolders.new,
  'Riverpod': RiverpodHolders.new,
  'BLoC': BlocHolders.new,
  'MobX': MobxHolders.new,
  'signals': SignalsHolders.new,
  'Redux': ReduxHolders.new,
};
