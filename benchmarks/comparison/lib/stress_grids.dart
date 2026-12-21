// Stress case A (FR-37): many stores, one listening widget each. Every
// library gets n counters shown as n tiles; "tick all" changes all of
// them, "tick one" changes one. Not counted in the code-size comparison.
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get/get.dart';

import 'shared.dart';

abstract class Grid {
  Widget build();
  void tickAll();
  void tickOne(int i);
  void dispose() {}
}

Widget _tile(int value) {
  Builds.hit('tile');
  return SizedBox(
    width: 36,
    height: 16,
    child: Text('$value', style: const TextStyle(fontSize: 10)),
  );
}

Widget _wrap(int n, Widget Function(int i) tile) => SingleChildScrollView(
  child: Wrap(children: [for (var i = 0; i < n; i++) tile(i)]),
);

// ---------------------------------------------------------------- Lucia

class LuciaGrid extends Grid {
  LuciaGrid(this.n) : cells = List.generate(n, (_) => Cell(0));
  final int n;
  final List<Cell<int>> cells;

  @override
  Widget build() => _wrap(n, (i) => Watch((_) => _tile(cells[i].state)));

  @override
  void tickAll() => batch(() {
    for (final c in cells) {
      c.set(c.state + 1);
    }
  });

  @override
  void tickOne(int i) => cells[i].set(cells[i].state + 1);
}

// ---------------------------------------------------------------- Riverpod

class _Counter extends Notifier<int> {
  @override
  int build() => 0;
  void inc() => state++;
}

final _counter = NotifierProvider.family<_Counter, int, int>((_) => _Counter());

class RiverpodGrid extends Grid {
  RiverpodGrid(this.n);
  final int n;
  final container = ProviderContainer(retry: (_, _) => null);

  @override
  Widget build() => UncontrolledProviderScope(
    container: container,
    child: _wrap(
      n,
      (i) => Consumer(builder: (_, ref, _) => _tile(ref.watch(_counter(i)))),
    ),
  );

  @override
  void tickAll() {
    for (var i = 0; i < n; i++) {
      container.read(_counter(i).notifier).inc();
    }
  }

  @override
  void tickOne(int i) => container.read(_counter(i).notifier).inc();

  @override
  void dispose() => container.dispose();
}

// ---------------------------------------------------------------- BLoC

class _CounterCubit extends Cubit<int> {
  _CounterCubit() : super(0);
  void inc() => emit(state + 1);
}

class BlocGrid extends Grid {
  BlocGrid(this.n) : cubits = List.generate(n, (_) => _CounterCubit());
  final int n;
  final List<_CounterCubit> cubits;

  @override
  Widget build() => _wrap(
    n,
    (i) => BlocBuilder<_CounterCubit, int>(
      bloc: cubits[i],
      builder: (_, v) => _tile(v),
    ),
  );

  @override
  void tickAll() {
    for (final c in cubits) {
      c.inc();
    }
  }

  @override
  void tickOne(int i) => cubits[i].inc();

  @override
  void dispose() {
    for (final c in cubits) {
      c.close();
    }
  }
}

// ---------------------------------------------------------------- GetX

class GetxGrid extends Grid {
  GetxGrid(this.n) : values = List.generate(n, (_) => 0.obs);
  final int n;
  final List<RxInt> values;

  @override
  Widget build() => _wrap(n, (i) => Obx(() => _tile(values[i].value)));

  @override
  void tickAll() {
    for (final v in values) {
      v.value++;
    }
  }

  @override
  void tickOne(int i) => values[i].value++;
}

final grids = <String, Grid Function(int n)>{
  'Lucia': LuciaGrid.new,
  'Riverpod': RiverpodGrid.new,
  'BLoC': BlocGrid.new,
  'GetX': GetxGrid.new,
};
