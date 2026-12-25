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

// Reads its parameter `count`, which shadows the top-level `count`: an edit
// must not make it read the top-level one. It keeps its old code.
final other = Cell(1000);
Derived<int> scaled(Cell<int> count) => Derived(() => count.state * 7);
final shadowed = scaled(other);

// Another closure of the constructor captures `tag`, so the VM keeps `tag`
// next to `this` in the context the formula captured: the formula reads
// only `this`, so it still reloads.
final callbacks = <int Function()>[];

class Panel {
  final items = Cell(4);
  late final Derived<int> built;
  Panel(String tag) {
    callbacks.add(() => tag.length);
    built = Derived(() => items.state * 11);
  }
}

final panel = Panel('p');

// Reads its parameter `items`, which shadows the field: kept.
class Shaded {
  final items = Cell(2000);
  late final Derived<int> built;
  Shaded(Cell<int> items, String tag) {
    callbacks.add(() => tag.length);
    built = Derived(() => items.state * 3);
  }
}

final shaded = Shaded(Cell(1), 's');

// Captures only its parameter `peer`, an instance of its own class, and
// not `this`; the field `peer` has the same name. That captured value is
// not the receiver: the formula reads a local, so it keeps its old code
// (not recompiled in instance scope to read a field `peer`).
class Twin {
  Twin(this.n);
  Twin.watching(Twin peer) : n = Cell(1) {
    built = Derived(() => peer.n.state * 5);
  }
  final Cell<int> n;
  late final Twin peer = Twin(Cell(100));
  late final Derived<int> built;
}

final twin = Twin.watching(Twin(Cell(7)));

void main() {
  void noop() {}
  doubled.addListener(noop);
  blocky.addListener(noop);
  torn.addListener(noop);
  cart.total.addListener(noop);
  shadowed.addListener(noop);
  panel.built.addListener(noop);
  shaded.built.addListener(noop);
  twin.built.addListener(noop);
  stdin.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
    switch (line) {
      case 'print':
        stdout.writeln(
          'STATE ${doubled.state} ${blocky.state} ${torn.state} '
          '${cart.total.state} ${count.state} ${shadowed.state} '
          '${panel.built.state} ${shaded.built.state} ${twin.built.state}',
        );
      case 'inc':
        count.set(count.state + 1);
      case 'reassemble':
        debugReassembleDerived();
    }
  });
  stdout.writeln('READY');
}
