// Leak soak: create and dispose 1,000,000 stores (with Derived, Effect, listeners, collections,
// undo, persistence, store-owned effects) and 1,000,000 Watch widgets, then force a GC through
// the VM service and check that every Lucia class is back to its baseline instance count and the
// Dart heap is back near its baseline.
//
//   flutter test --enable-vmservice test/leak_soak_test.dart [--dart-define=STORES=1000000]
//   [--dart-define=PUMPS=100000]   (10 Watch widgets per pump)
// ignore_for_file: invalid_use_of_protected_member, avoid_print
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

import 'vm_heap.dart';

const _stores = int.fromEnvironment('STORES', defaultValue: 1000000);
const _pumps = int.fromEnvironment('PUMPS', defaultValue: 100000);
const _libs = ['package:lucia/', 'package:flutter_lucia/'];
const _slackInstances = 16;
const _slackHeapBytes = 4 * 1024 * 1024;

final class Counter extends Store<int> {
  Counter() : super(0);
  void inc() => set(state + 1);
}

final class Notes extends Store<List<String>> with Undo<List<String>> {
  Notes() : super(const []) {
    own(Cell<int>(0)); // owned resource, disposed with the store
    effect(() => _len = state.length); // store-owned effect
  }
  int _len = 0;
  int get len => _len;
  void add(String s) => set([...state, s]);
}

void report(String what, HeapSnapshot base, HeapSnapshot now) {
  final grown = <String>[];
  now.instances.forEach((k, v) {
    final b = base.instances[k] ?? 0;
    if (v - b > 0) grown.add('$k ${v - b > _slackInstances ? '!!' : ''}+${v - b} ($b -> $v)');
  });
  print('$what: heap ${base.heapUsage ~/ 1024} KB -> ${now.heapUsage ~/ 1024} KB '
      '(${(now.heapUsage - base.heapUsage) ~/ 1024} KB), external ${base.external ~/ 1024} -> '
      '${now.external ~/ 1024} KB; ${now.instances.length} Lucia classes tracked, ${now.instances.values.fold(0, (a, b) => a + b)} live instances; grown: ${grown.isEmpty ? 'none' : grown.join(', ')}');
}

/// The classes (any library) whose live bytes grew most between two snapshots.
String topGrowth(HeapSnapshot a, HeapSnapshot b, [int n = 8]) {
  final d = <String, int>{};
  b.bytes.forEach((k, v) => d[k] = v - (a.bytes[k] ?? 0));
  final top = d.entries.where((e) => e.value > 0).toList()..sort((x, y) => y.value.compareTo(x.value));
  return top.take(n).map((e) => '${e.key} +${e.value ~/ 1024} KB').join(', ');
}

void expectBack(HeapSnapshot base, HeapSnapshot now) {
  now.instances.forEach((k, v) {
    expect(v - (base.instances[k] ?? 0), lessThanOrEqualTo(_slackInstances), reason: '$k leaked');
  });
  expect(now.heapUsage - base.heapUsage, lessThan(_slackHeapBytes), reason: 'Dart heap did not return');
}

void churnStores(int n, MemoryStorage storage) {
  for (var i = 0; i < n; i++) {
    final c = Cell<int>(i);
    final d = Derived<int>(() => c.state * 2);
    var seen = 0;
    final e = Effect(() => seen = d.state);
    void l() => seen++;
    c.addListener(l);
    final list = ListCell<int>([1, 2]);
    final set = SetCell<int>({1});
    final map = MapCell<int, int>({1: 1});
    final sum = Derived<int>(() => list.length + set.length + map.length);
    sum.addListener(l);
    final notes = Notes()..add('x');
    notes.undo();
    final p = PersistedCell<int>('leak_key', 0); // same key every time
    final u = ListCell<int>.undoable(initial: [i]);
    batch(() {
      c.set(i + 1);
      list.add(i);
      set.add(i);
      map[i] = i;
      p.set(i);
      u.add(1);
    });
    u.undo();
    final sub = notes.listen(() => c.state, (int a, int b) => seen += b);
    if (seen < 0 || notes.len < 0) throw StateError('unreachable');
    sub.dispose();
    c.removeListener(l);
    sum.removeListener(l);
    e.dispose();
    for (final s in <Disposable>[sum, d, c, list, set, map, notes, p, u]) {
      s.dispose();
    }
  }
}

class Owned extends StatefulWidget {
  const Owned({super.key, required this.i});
  final int i;
  @override
  State<Owned> createState() => _OwnedState();
}

class _OwnedState extends State<Owned> {
  late final Cell<int> cell = Cell<int>(widget.i);
  late final Derived<int> twice = Derived<int>(() => cell.state * 2);
  @override
  void dispose() {
    twice.dispose();
    cell.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Watch((context) {
    final c = context.of<Counter>();
    return Text('${c.state} ${twice.state}', textDirection: TextDirection.ltr);
  });
}

Widget tree(int i) => Scope(
  create: [Counter.new],
  child: Column(
    children: [
      for (var k = 0; k < 9; k++) Owned(i: i + k),
      Watch((context) {
        final c = context.of<Counter>();
        return GestureDetector(onTap: c.inc, child: Text('n ${c.state}', textDirection: TextDirection.ltr));
      }),
    ],
  ),
);

void main() {
  late VmHeap vm;
  late MemoryStorage storage;

  setUpAll(() async {
    storage = MemoryStorage();
    Lucia.storage = storage;
    vm = await VmHeap.connect();
  });
  tearDownAll(() => vm.close());

  test('create/dispose $_stores stores: Lucia instances and heap return to baseline', () async {
    churnStores(2000, storage); // warm-up: lazy statics, JIT, caches
    await Future<void>.delayed(Duration.zero);
    final base = await vm.snapshot(_libs);
    final sw = Stopwatch()..start();
    for (var done = 0; done < _stores;) {
      final n = (_stores - done).clamp(0, 250000);
      churnStores(n, storage);
      done += n;
      await Future<void>.delayed(Duration.zero); // let scheduled saves run
      report('stores $done (${sw.elapsed.inSeconds}s)', base, await vm.snapshot(_libs));
    }
    final end = await vm.snapshot(_libs);
    print('largest growth by class (all libraries): ${topGrowth(base, end)}');
    expectBack(base, end);
  }, timeout: Timeout.none);

  testWidgets('mount/unmount ${_pumps * 10} Watch widgets: instances and heap return', (tester) async {
    Future<HeapSnapshot> snap() async => (await tester.runAsync(() => vm.snapshot(_libs)))!;
    // Warm-up (JIT, caches, first-use allocations in the framework and flutter_test): the
    // baseline is taken after it, so only growth that keeps coming counts.
    for (var i = 0; i < 5000; i++) {
      await tester.pumpWidget(tree(i));
      if (i % 10 == 0) {
        await tester.tap(find.textContaining('n '));
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox());
    }
    final base = await snap();
    final sw = Stopwatch()..start();
    for (var i = 0; i < _pumps; i++) {
      await tester.pumpWidget(tree(i));
      if (i % 10 == 0) {
        await tester.tap(find.textContaining('n '));
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox());
      if ((i + 1) % 20000 == 0) report('pumps ${i + 1} (${sw.elapsed.inSeconds}s)', base, await snap());
    }
    final end = await snap();
    report('final', base, end);
    print('largest growth by class (all libraries): ${topGrowth(base, end)}');
    expectBack(base, end);
  }, timeout: Timeout.none);
}
