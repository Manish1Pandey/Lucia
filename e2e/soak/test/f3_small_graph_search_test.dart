// Searches small random Derived graphs (cells, one MapCell, listeners, effects) for the smallest
// one where a listener on a Derived fires more than once for one change, or fires without a
// change, with NO reentrant-read error (F2) involved. Prints it as Dart code.
//   flutter test test/f3_small_graph_search_test.dart --dart-define=TRIALS=300000
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

const _trials = int.fromEnvironment('TRIALS', defaultValue: 200000);
const _seed = int.fromEnvironment('SEED', defaultValue: 11);
/// STALE=true: look only for a Derived whose read value differs from recomputation, or an effect
/// that saw old values, after a write (finding F4).
const _stale = bool.fromEnvironment('STALE');

class D {
  D(this.kids, this.mod, {this.cond = false});
  final List<int> kids;
  final int mod; // 0 = plain sum
  final bool cond; // kids[0].isEven ? kids[1] : kids[2] (dynamic dependencies)
}

class Spec {
  Spec(this.cells, this.ds, this.listen, this.effects, this.writes);
  final int cells; // node 0..cells-1 cells, node `cells` the map, then deriveds
  final List<D> ds;
  final List<int> listen; // derived indices with a counting listener, in order
  final List<List<int>> effects;
  final List<List<int>> writes; // [-1, k, v] map[k] = v, else [cell, v]
  int get size => ds.length + listen.length + effects.length + writes.length;

  String name(int i) => i < cells ? 'c$i' : (i == cells ? 'm' : 'd${i - cells - 1}');
  String read(int i) => i == cells ? 'msum(m)' : '${name(i)}.state';

  String code() {
    final b = StringBuffer('int msum(MapCell<int, int> m) { var s = 0; m.forEach((k, v) => s += v); return s + m.length * 10; }\n');
    for (var i = 0; i < cells; i++) {
      b.writeln('final c$i = Cell<int>(0);');
    }
    b.writeln('final m = MapCell<int, int>();');
    for (var i = 0; i < ds.length; i++) {
      final sum = ds[i].kids.map(read).join(' + ');
      final k = ds[i].kids;
      b.writeln(ds[i].cond
          ? 'final d$i = Derived<int>(() => ${read(k[0])}.isEven ? ${read(k[1])} : ${read(k[2])});'
          : 'final d$i = Derived<int>(() => ${ds[i].mod == 0 ? sum : '($sum) % ${ds[i].mod}'});');
    }
    for (final l in listen) {
      b.writeln('d$l.addListener(() => fires$l++);');
    }
    for (final e in effects) {
      b.writeln('Effect(() => seen = [${e.map(read).join(', ')}]);');
    }
    String stmt(List<int> w) => w[0] < 0 ? 'm[${w[1]}] = ${w[2]};' : 'c${w[0]}.set(${w[1]});';
    for (final w in writes) {
      if (w[0] == -2) {
        final a = w.sublist(1, w[1] < 0 ? 4 : 3), b2 = w.sublist(a.length + 1);
        b.writeln('batch(() { ${stmt(a)} ${stmt(b2)} });');
      } else {
        b.writeln(stmt(w));
      }
    }
    return b.toString();
  }
}

Spec randomSpec(Random r) {
  final cells = 1 + r.nextInt(2);
  final nd = 2 + r.nextInt(5);
  final ds = <D>[];
  for (var i = 0; i < nd; i++) {
    final avail = cells + 1 + i;
    if (r.nextInt(3) == 0) {
      ds.add(D([for (var k = 0; k < 3; k++) r.nextInt(avail)], 0, cond: true));
    } else {
      ds.add(D([for (var k = 0; k < 1 + r.nextInt(3); k++) r.nextInt(avail)], r.nextBool() ? 0 : 2 + r.nextInt(4)));
    }
  }
  final listen = [for (var i = 0; i < 1 + r.nextInt(3); i++) r.nextInt(nd)];
  final effects = [
    for (var e = 0; e < r.nextInt(2); e++) [for (var k = 0; k < 1 + r.nextInt(2); k++) r.nextInt(cells + 1 + nd)],
  ];
  List<int> one() => r.nextBool() ? [-1, r.nextInt(3), r.nextInt(4)] : [r.nextInt(cells), r.nextInt(4)];
  final writes = [
    for (var i = 0; i < 1 + r.nextInt(4); i++) r.nextInt(3) == 0 ? [-2, ...one(), ...one()] : one(),
  ];
  return Spec(cells, ds, listen, effects, writes);
}

int msum(MapCell<int, int> m) {
  var s = 0;
  m.forEach((k, v) => s += v);
  return s + m.length * 10;
}

/// Returns a description of the first wrong fire count, or null (also null when F2 fired).
String? run(Spec s) {
  final cellModel = List<int>.filled(s.cells, 0);
  final mapModel = <int, int>{};
  int truth(int i) {
    if (i < s.cells) return cellModel[i];
    if (i == s.cells) {
      var t = 0;
      mapModel.forEach((k, v) => t += v);
      return t + mapModel.length * 10;
    }
    final d = s.ds[i - s.cells - 1];
    if (d.cond) return truth(d.kids[0]).isEven ? truth(d.kids[1]) : truth(d.kids[2]);
    var v = 0;
    for (final k in d.kids) {
      v += truth(k);
    }
    return d.mod == 0 ? v : v % d.mod;
  }

  String? bad;
  var f2 = false;
  runZonedGuarded(() {
    final cells = [for (var i = 0; i < s.cells; i++) Cell<int>(0)];
    final m = MapCell<int, int>();
    final reads = <int Function()>[for (final c in cells) () => c.state, () => msum(m)];
    final derived = <Derived<int>>[];
    for (final d in s.ds) {
      final mine = List<int Function()>.of(reads);
      final dd = Derived<int>(() {
        if (d.cond) return mine[d.kids[0]]().isEven ? mine[d.kids[1]]() : mine[d.kids[2]]();
        var v = 0;
        for (final k in d.kids) {
          v += mine[k]();
        }
        return d.mod == 0 ? v : v % d.mod;
      });
      derived.add(dd);
      reads.add(() => dd.state);
    }
    final fires = <int, int>{};
    for (final l in s.listen) {
      derived[l].addListener(() => fires[l] = (fires[l] ?? 0) + 1);
    }
    final seen = List<List<int>>.filled(s.effects.length, const []);
    final effects = [
      for (var e = 0; e < s.effects.length; e++) Effect(() => seen[e] = [for (final k in s.effects[e]) reads[k]()]),
    ];
    for (final w in s.writes) {
      final before = {for (final l in s.listen) l: truth(s.cells + 1 + l)};
      fires.clear();
      void apply(List<int> w) {
        if (w[0] < 0) {
          m[w[1]] = w[2];
          mapModel[w[1]] = w[2];
        } else {
          cells[w[0]].set(w[1]);
          cellModel[w[0]] = w[1];
        }
      }
      if (w[0] == -2) {
        final a = w.sublist(1, w[1] < 0 ? 4 : 3), b2 = w.sublist(a.length + 1);
        batch(() {
          apply(a);
          apply(b2);
        });
      } else {
        apply(w);
      }
      if (f2) return;
      if (_stale) {
        for (var i = 0; i < derived.length; i++) {
          final got = derived[i].peek, want = truth(s.cells + 1 + i);
          if (got != want) {
            bad ??= 'd$i reads $got but recomputes to $want after '
                '${w[0] < 0 ? 'm[${w[1]}] = ${w[2]}' : 'c${w[0]}.set(${w[1]})'}';
          }
        }
        for (var e = 0; e < effects.length; e++) {
          final want = [for (final k in s.effects[e]) truth(k)];
          if (seen[e].join(',') != want.join(',')) {
            bad ??= 'effect $e saw ${seen[e]} but values are $want after '
                '${w[0] < 0 ? 'm[${w[1]}] = ${w[2]}' : 'c${w[0]}.set(${w[1]})'}';
          }
        }
        continue;
      }
      for (final l in s.listen.toSet()) {
        final changed = truth(s.cells + 1 + l) != before[l];
        final perListener = s.listen.where((x) => x == l).length;
        final got = fires[l] ?? 0;
        final want = changed ? perListener : 0;
        if (got != want) {
          bad ??= 'd$l ${changed ? 'changed' : 'unchanged'} (${before[l]} -> ${truth(s.cells + 1 + l)}) '
              'after ${w[0] < 0 ? 'm[${w[1]}] = ${w[2]}' : 'c${w[0]}.set(${w[1]})'}: $got fire(s), want $want';
        }
      }
    }
    for (final e in effects) {
      e.dispose();
    }
  }, (error, _) {
    if (error is StateError && error.message.contains('reads itself')) {
      f2 = true;
    } else {
      bad ??= 'uncaught $error';
    }
  });
  return f2 ? null : bad;
}

void main() {
  test('smallest wrong-fire-count graph without F2', () {
    final r = Random(_seed);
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
    print('trials $_trials, wrong-fire graphs $failures');
    if (best != null) print('smallest (size ${best.size}): $why\n${best.code()}');
  }, timeout: Timeout.none);
}
