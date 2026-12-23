// Fixture for hot_inline_reload_test.dart: inline Derived formulas that the
// test edits and hot reloads. Commands on stdin: `print` (prints STATE),
// `inc` (raises count) and `reassemble` (what flutter_lucia runs after a
// hot reload).
import 'dart:convert';
import 'dart:io';

import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugReassembleDerived;

final count = Cell(5);
final doubled = Derived(() => count.state * 2);
final blocky = Derived(() {
  final v = count.state;
  return v + 100;
});

int named() => count.state - 1;
final torn = Derived(named);

class Cart {
  final items = Cell(3);
  late final total = Derived(() => items.state * 10);
}

final cart = Cart();

void main() {
  void noop() {}
  doubled.addListener(noop);
  blocky.addListener(noop);
  torn.addListener(noop);
  cart.total.addListener(noop);
  stdin.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
    switch (line) {
      case 'print':
        stdout.writeln(
          'STATE ${doubled.state} ${blocky.state} ${torn.state} '
          '${cart.total.state} ${count.state}',
        );
      case 'inc':
        count.set(count.state + 1);
      case 'reassemble':
        debugReassembleDerived();
    }
  });
  stdout.writeln('READY');
}
