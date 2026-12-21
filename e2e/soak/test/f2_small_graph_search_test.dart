// Searches small random Derived graphs for the smallest one where an Effect or a watched Derived
// ends with a stale value (consequence of finding F2). Prints it as Dart code.
//   flutter test test/f2_small_graph_search_test.dart --dart-define=TRIALS=200000
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

const _trials = int.fromEnvironment('TRIALS', defaultValue: 100000);

class Spec {
  Spec(this.cells, this.derived, this.effects, this.watchOrder, this.sets);
  final int cells;
  final List<List<int>> derived; // node index list read in order; nodes 0..cells-1 are cells
  final List<List<int>> effects;
  final List<int> watchOrder; // derived indices given a listener, in order, before effects
  final List<List<int>> sets; // [cell, value]
  int get size => derived.length + effects.length + sets.length + watchOrder.length;

  String code() {
    final b = StringBuffer();
    String n(int i) => i < cells ? 'c$i' : 'd${i - cells}';
    for (var i = 0; i < cells; i++) {
      b.writeln('final c$i = Cell<int>(0);');
    }
    for (var i = 0; i < derived.length; i++) {
      b.writeln('final d$i = Derived<int>(() => ${derived[i].map((k) => '${n(k)}.state').join(' + ')} + ${i + 1});');
    }
    for (final w in watchOrder) {
      b.writeln('d$w.addListener(() {});');
    }
    for (var i = 0; i < effects.length; i++) {
      b.writeln('Effect(() => seen$i = [${effects[i].map((k) => '${n(k)}.state').join(', ')}]);');
    }
    for (final s in sets) {
      b.writeln('c${s[0]}.set(${s[1]});');
    }
    return b.toString();
  }
}

Spec randomSpec(Random r) {
  final cells = 1 + r.nextInt(2);
  final nd = 2 + r.nextInt(4);
  final derived = <List<int>>[];
  for (var i = 0; i < nd; i++) {
    final avail = cells + i;
    derived.add([for (var k = 0; k < 1 + r.nextInt(3); k++) r.nextInt(avail)]);
  }
  final total = cells + nd;
  final effects = [
    for (var e = 0; e < 1 + r.nextInt(2); e++) [for (var k = 0; k < 1 + r.nextInt(3); k++) cells + r.nextInt(nd)],
  ];
  final watch = [for (var i = 0; i < r.nextInt(3); i++) r.nextInt(nd)];
  final sets = [for (var i = 0; i < 1 + r.nextInt(3); i++) [r.nextInt(cells), 1 + r.nextInt(5)]];
  assert(total > 0);
  return Spec(cells, derived, effects, watch, sets);
}

/// Returns a description of the first stale value, or null.
String? run(Spec s) {
  final cellModel = List<int>.filled(s.cells, 0);
  int truth(int i) {
    if (i < s.cells) return cellModel[i];
    final ks = s.derived[i - s.cells];
    var v = i - s.cells + 1;
    for (final k in ks) {
      v += truth(k);
    }
    return v;
  }

  String? bad;
  runZonedGuarded(() {
    final cells = [for (var i = 0; i < s.cells; i++) Cell<int>(0)];
    final nodes = <Readable<int>>[...cells];
    for (var i = 0; i < s.derived.length; i++) {
      final ks = s.derived[i];
      final plus = i + 1;
      final mine = List<Readable<int>>.of(nodes);
      nodes.add(Derived<int>(() {
        var v = plus;
        for (final k in ks) {
          v += mine[k].state;
        }
        return v;
      }));
    }
    for (final w in s.watchOrder) {
      nodes[s.cells + w].addListener(() {});
    }
    final seen = List<List<int>>.filled(s.effects.length, const []);
    final effects = <Effect>[];
    for (var e = 0; e < s.effects.length; e++) {
      final ks = s.effects[e];
      effects.add(Effect(() => seen[e] = [for (final k in ks) nodes[k].state]));
    }
    for (final st in s.sets) {
      cells[st[0]].set(st[1]);
      cellModel[st[0]] = st[1];
      for (var e = 0; e < s.effects.length; e++) {
        final want = [for (final k in s.effects[e]) truth(k)];
        if (seen[e].join(',') != want.join(',')) {
          bad ??= 'effect $e saw ${seen[e]} but values are $want after c${st[0]}.set(${st[1]})';
        }
      }
    }
    for (final e in effects) {
      e.dispose();
    }
  }, (error, _) {});
  return bad;
}

void main() {
  test('smallest stale-effect graph', () {
    final r = Random(7);
    Spec? best;
    String? why;
    var failures = 0;
    for (var t = 0; t < _trials; t++) {
      final s = randomSpec(r);
      final b = run(s);
      if (b != null) {
        failures++;
        if (best == null || s.size < best.size) {
          best = s;
          why = b;
        }
      }
    }
    print('trials $_trials, stale-effect graphs $failures');
    if (best != null) print('smallest (size ${best.size}): $why\n${best.code()}');
  }, timeout: Timeout.none);
}
