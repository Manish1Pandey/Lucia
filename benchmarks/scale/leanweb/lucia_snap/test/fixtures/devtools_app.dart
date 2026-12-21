// A tiny app for fr33_devtools_test.dart: makes stores, changes them, then
// waits (with the VM service on) until stdin closes. Every store here is
// made before the test connects to the VM service, unless a command makes
// it later.
import 'dart:io';

import 'package:lucia/lucia.dart';

class CounterStore extends Store<int> {
  CounterStore() : super(0);
  void increment() => set(state + 1);
}

class TempStore extends Store<int> {
  TempStore() : super(7);
}

class NameStore extends Store<String> {
  NameStore() : super('ana', label: 'name');
  void rename(String value) => set(value);
}

class LateStore extends Store<int> {
  LateStore() : super(1);
}

Future<void> main() async {
  final counter = CounterStore();
  final name = NameStore();
  final count = Cell(5, label: 'count');
  final ids = ListCell<int>([1])..label = 'ids';
  TempStore? temp;
  final kept = <Object>[];
  stdout.writeln('READY');
  await for (final line in stdin.transform(const SystemEncoding().decoder)) {
    for (final command in line.trim().split(RegExp(r'\s+'))) {
      if (command == 'inc') counter.increment();
      if (command == 'rename') name.rename('bo');
      if (command == 'temp') temp = TempStore();
      if (command == 'dispose-temp') temp?.dispose();
      if (command == 'late') kept.add(LateStore());
      if (command == 'cell-set') count.set(count.state + 1);
      if (command == 'cell-value') count.value++;
      if (command == 'cell-update') count.update((v) => v * 2);
      if (command == 'many') {
        for (var i = 0; i < 1000; i++) {
          kept.add(Cell(i));
        }
      }
      if (command == 'print') {
        stdout.writeln('STATE ${counter.state} ${name.state} ${ids.length}');
      }
    }
  }
}
