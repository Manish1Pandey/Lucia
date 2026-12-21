// What Lucia allocates at startup and per change, against a plain setState app with the same UI.
// Uses the VM service allocation accumulators (getAllocationProfile reset/accumulatedSize), so it
// counts every byte allocated (not only what stays live), per class, for both apps.
// Run: flutter test --enable-vmservice test/alloc_profile_test.dart --timeout 20m
import 'package:flutter/material.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

import 'vm_heap.dart';

const _changes = int.fromEnvironment('CHANGES', defaultValue: 10000);
const _mounts = int.fromEnvironment('MOUNTS', defaultValue: 300);

class Todo {
  const Todo(this.id, this.title, this.done);
  final int id;
  final String title;
  final bool done;
  Todo toggled() => Todo(id, title, !done);
}

class CounterView extends StatelessWidget {
  const CounterView(this.count, this.onInc, {super.key});
  final int count;
  final VoidCallback onInc;
  @override
  Widget build(BuildContext context) => ListTile(
        title: Text('Count: $count'),
        trailing: IconButton(icon: const Icon(Icons.add), onPressed: onInc),
      );
}

class TodoView extends StatelessWidget {
  const TodoView({super.key, required this.todos, required this.onToggle});
  final List<Todo> todos;
  final void Function(int) onToggle;
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final t in todos)
          CheckboxListTile(value: t.done, title: Text(t.title), onChanged: (_) => onToggle(t.id)),
      ]);
}

Widget page(Widget counter, Widget todos) => MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('Size')),
        body: ListView(children: [counter, todos]),
      ),
    );

/// The three actions of the startup bench (inc, add, toggle), set by whichever app is mounted.
abstract final class Drive {
  static late VoidCallback inc;
  static late void Function(String) add;
  static late void Function(int) toggle;
}

// ---- baseline: setState
class BaseApp extends StatefulWidget {
  const BaseApp({super.key});
  @override
  State<BaseApp> createState() => _BaseAppState();
}

class _BaseAppState extends State<BaseApp> {
  int count = 0;
  List<Todo> todos = [];
  @override
  Widget build(BuildContext context) {
    Drive.inc = () => setState(() => count++);
    Drive.add = (t) => setState(() => todos = [...todos, Todo(todos.length, t, false)]);
    Drive.toggle = (id) => setState(() => todos = [for (final t in todos) t.id == id ? t.toggled() : t]);
    return page(CounterView(count, Drive.inc), TodoView(todos: todos, onToggle: Drive.toggle));
  }
}

// ---- Lucia: same as lucia-e2e/startup/apps/lucia
class Counter {
  final count = 0.cell;
  void increment() => count.value++;
}

class Todos {
  final items = ListCell<Todo>();
  void add(String t) => items.add(Todo(items.length, t, false));
  void toggle(int id) => items.set([for (final t in items.state) t.id == id ? t.toggled() : t]);
}

Widget luciaApp() => Scope(
      create: [Counter.new, Todos.new],
      child: Builder(builder: (context) {
        final c = context.of<Counter>();
        final t = context.of<Todos>();
        Drive.inc = c.increment;
        Drive.add = t.add;
        Drive.toggle = t.toggle;
        return page(
          Watch((_) => CounterView(c.count.value, c.increment)),
          Watch((_) => TodoView(todos: t.items.state, onToggle: t.toggle)),
        );
      }),
    );

final apps = <String, Widget Function()>{'baseline': () => const BaseApp(), 'lucia': luciaApp};

/// Accumulated bytes / instances per class since the last reset.
Map<String, (int, int)> accumulated(Map<String, Object?> profile) {
  final out = <String, (int, int)>{};
  for (final m in (profile['members']! as List).cast<Map<String, Object?>>()) {
    final cls = m['class']! as Map<String, Object?>;
    final lib = (cls['library'] as Map<String, Object?>?)?['uri'] as String? ?? '';
    final b = (m['accumulatedSize'] as int?) ?? 0;
    final n = (m['instancesAccumulated'] as int?) ?? 0;
    if (b == 0 && n == 0) continue;
    out['${lib.split('/').last}::${cls['name']}'] = (b, n);
  }
  return out;
}

Map<String, int> live(Map<String, Object?> profile, bool Function(String lib) keep) {
  final out = <String, int>{};
  for (final m in (profile['members']! as List).cast<Map<String, Object?>>()) {
    final cls = m['class']! as Map<String, Object?>;
    final lib = (cls['library'] as Map<String, Object?>?)?['uri'] as String? ?? '';
    if (!keep(lib)) continue;
    final b = (m['bytesCurrent'] as int?) ?? 0;
    if (b > 0) out['${lib.split('/').last}::${cls['name']}'] = b;
  }
  return out;
}

int total(Map<String, (int, int)> a) => a.values.fold(0, (s, v) => s + v.$1);

void printDiff(String title, Map<String, (int, int)> base, Map<String, (int, int)> lucia, {int top = 25}) {
  final keys = {...base.keys, ...lucia.keys};
  final rows = [
    for (final k in keys) (k, (lucia[k]?.$1 ?? 0) - (base[k]?.$1 ?? 0), (lucia[k]?.$2 ?? 0) - (base[k]?.$2 ?? 0)),
  ]..sort((a, b) => b.$2.abs().compareTo(a.$2.abs()));
  print('ALLOC $title: baseline ${total(base)} B, lucia ${total(lucia)} B, '
      'diff ${total(lucia) - total(base)} B');
  for (final r in rows.take(top)) {
    print('ALLOC   ${r.$2 >= 0 ? '+' : ''}${r.$2} B  ${r.$3 >= 0 ? '+' : ''}${r.$3} inst  ${r.$1}');
  }
}

Future<void> drive(WidgetTester t, int changes) async {
  for (var i = 0; i < changes; i++) {
    final j = i % 50;
    if (j == 0 && i < 1000) {
      Drive.add('todo $i');
    } else if (j == 25) {
      Drive.toggle((i ~/ 50) % 20);
    } else {
      Drive.inc();
    }
    if (j == 49) await t.pump();
  }
  await t.pump();
}

void main() {
  late VmHeap heap;
  setUpAll(() async => heap = await VmHeap.connect());
  tearDownAll(() => heap.close());

  final mount = <String, Map<String, (int, int)>>{};
  final change = <String, Map<String, (int, int)>>{};
  final retained = <String, Map<String, int>>{};

  for (final name in apps.keys) {
    testWidgets('alloc $name', (t) async {
      // Warm up once (class init, first-time caches), then measure a fresh mount.
      await t.pumpWidget(apps[name]!());
      await t.pumpWidget(const SizedBox());
      await t.pump();
      await t.runAsync(() => heap.allocationProfile(reset: true, gc: true));
      await t.pumpWidget(apps[name]!());
      mount[name] = accumulated((await t.runAsync(() => heap.allocationProfile()))!);
      await t.pump();
      await t.runAsync(() => heap.allocationProfile(reset: true, gc: true));
      await drive(t, _changes);
      change[name] = accumulated((await t.runAsync(() => heap.allocationProfile()))!);
      retained[name] = live(
        (await t.runAsync(() => heap.allocationProfile(gc: true)))!,
        (lib) => lib.contains('package:lucia/') || lib.contains('package:flutter_lucia/'),
      );
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('mount and change time', (t) async {
    final times = {for (final n in apps.keys) n: <int>[]};
    final changeTimes = {for (final n in apps.keys) n: <int>[]};
    final sw = Stopwatch();
    for (var i = 0; i < _mounts; i++) {
      for (final name in (i.isEven ? apps.keys : apps.keys.toList().reversed)) {
        sw
          ..reset()
          ..start();
        await t.pumpWidget(apps[name]!());
        sw.stop();
        times[name]!.add(sw.elapsedMicroseconds);
        if (i % 10 == 0) {
          sw
            ..reset()
            ..start();
          await drive(t, 500);
          sw.stop();
          changeTimes[name]!.add(sw.elapsedMicroseconds);
        }
        await t.pumpWidget(const SizedBox());
      }
    }
    int med(List<int> l) => (l.toList()..sort())[l.length ~/ 2];
    for (final n in apps.keys) {
      print('TIME $n mount median ${med(times[n]!)} us (n ${times[n]!.length}); '
          '500 changes median ${med(changeTimes[n]!)} us (n ${changeTimes[n]!.length})');
    }
  });

  tearDownAll(() {
    printDiff('mount (first frame, after warm-up)', mount['baseline']!, mount['lucia']!);
    printDiff('$_changes changes', change['baseline']!, change['lucia']!);
    final r = retained['lucia']!;
    print('RETAINED lucia classes after $_changes changes (bytes, after GC): '
        '${r.values.fold(0, (s, v) => s + v)} B');
    for (final e in (r.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(15)) {
      print('RETAINED   ${e.value} B  ${e.key}');
    }
  });
}
