// Scale benchmarks: many state holders at once, no widgets.
//
// Each library gets its basic holder of an int with ONE listener attached,
// the same shapes as lib/bench/core.dart's plain row:
//   Lucia     Cell<int> + addListener
//   Riverpod  NotifierProvider<_, int> in one ProviderContainer + listen
//   BLoC      Cubit<int> + stream.listen
//   GetX      RxInt + ever
//   Provider  ChangeNotifier + addListener
//   MobX      Observable<int> + reaction (writes through runInAction)
//   signals   signal(0) + effect
//   Redux     Store<int> (syncStream) + onChange.listen
//
// The listener is a shared top-level function wherever the library allows it,
// so no library pays for a per-holder closure the others do not. MobX
// (reaction's tracking function) and signals (effect body) need a closure per
// holder by design; that is part of their real cost.
import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get/get.dart';
import 'package:mobx/mobx.dart' as mobx show Observable, reaction, runInAction;
import 'package:redux/redux.dart' as redux;
import 'package:signals_flutter/signals_flutter.dart' as sig;

/// Holders in the memory test.
const memoryHolders = 100000;

/// Holders in the timing test.
const opsHolders = 10000;

/// Listener calls seen so far, by every library's listener.
int calls = 0;

void _tick0() => calls++;
void _tick1(Object? _) => calls++;
void _tick2(Object? _, Object? _) => calls++;

/// A population of holders of one library.
abstract class Holders {
  /// Creates [count] holders of an int (0), each with one listener attached.
  void create(int count);

  /// Sets holder [i] to [v] (always a new value, so every library notifies).
  void set(int i, int v);

  /// Lets listeners that are delivered asynchronously (streams) run.
  Future<void> flush() => Future<void>.delayed(Duration.zero);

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
      (_) => Cell<int>(0)..addListener(_tick0),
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
      (i) => _container.listen<int>(providers[i], _tick2),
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
      (i) => _cubits[i].stream.listen(_tick1),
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

// ---- GetX ----
class GetxHolders extends Holders {
  late List<RxInt> _rx;
  late List<Worker> _workers;
  @override
  int get harnessLists => 2;
  @override
  void create(int count) {
    _rx = List.generate(count, (_) => 0.obs, growable: false);
    _workers = List.generate(
      count,
      (i) => ever<int>(_rx[i], _tick1),
      growable: false,
    );
  }

  @override
  void set(int i, int v) => _rx[i].value = v;
  @override
  Future<void> dispose() async {
    for (var i = 0; i < _rx.length; i++) {
      _workers[i].dispose();
      _rx[i].close();
    }
  }
}

// ---- Provider / ChangeNotifier ----
class _ScaleModel extends ChangeNotifier {
  int value = 0;
  void set(int v) {
    value = v;
    notifyListeners();
  }
}

class ProviderHolders extends Holders {
  late List<_ScaleModel> _models;
  @override
  int get harnessLists => 1;
  @override
  void create(int count) {
    _models = List.generate(
      count,
      (_) => _ScaleModel()..addListener(_tick0),
      growable: false,
    );
  }

  @override
  void set(int i, int v) => _models[i].set(v);
  @override
  Future<void> dispose() async {
    for (final m in _models) {
      m.dispose();
    }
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
      return mobx.reaction<int>((_) => o.value, _tick1);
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
        s.value;
        calls++;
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
      (i) => _stores[i].onChange.listen(_tick1),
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

/// signals with its default debug observer off (fill 2026-12-21): in debug
/// builds (flutter test) signals 7 sets `SignalsObserver.instance` to a
/// DevTools observer that logs every update with the value's toString;
/// release builds have none. Measured both ways.
class SignalsNoObserverHolders extends SignalsHolders {
  @override
  void create(int count) {
    sig.SignalsObserver.instance = null;
    super.create(count);
  }
}

final scaleRow = <String, Holders Function()>{
  'Lucia': LuciaHolders.new,
  'Riverpod': RiverpodHolders.new,
  'BLoC': BlocHolders.new,
  'GetX': GetxHolders.new,
  'Provider': ProviderHolders.new,
  'MobX': MobxHolders.new,
  'signals': SignalsHolders.new,
  'Redux': ReduxHolders.new,
  'signals-noobs': SignalsNoObserverHolders.new,
};
