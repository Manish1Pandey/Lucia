// A/B bench for the fuzz fix (deferred Derived notifications): set, derived
// update (row 7 workload), a 3-deep chain and a diamond, Lucia only.
// Usage: d <workload>   prints "<workload> <ns per update>" (best of 40 runs).
import 'package:lucia/lucia.dart';

const n = 200000;

@pragma('vm:never-inline')
int setCell() {
  final count = Cell(0);
  var sink = 0;
  count.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += count.state * 2;
  }
  return sink;
}

@pragma('vm:never-inline')
int derived() {
  final count = Cell(0);
  final doubled = Derived(() => count.state * 2);
  var sink = 0;
  doubled.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += doubled.state;
  }
  doubled.dispose();
  return sink;
}

@pragma('vm:never-inline')
int chain() {
  final count = Cell(0);
  final a = Derived(() => count.state + 1);
  final b = Derived(() => a.state * 2);
  final c = Derived(() => b.state - 3);
  var sink = 0;
  c.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += c.state;
  }
  c.dispose();
  return sink;
}

@pragma('vm:never-inline')
int diamond() {
  final count = Cell(0);
  final a = Derived(() => count.state * 2);
  final b = Derived(() => count.state + a.state);
  final d = Derived(() => a.state + b.state);
  var sink = 0;
  b.addListener(() {});
  d.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += d.state;
  }
  d.dispose();
  return sink;
}

void main(List<String> args) {
  final all = {'set': setCell, 'derived': derived, 'chain': chain, 'diamond': diamond};
  final w = all[args[0]]!;
  final warm = Stopwatch()..start();
  var runs = 0;
  while (runs < 30 || warm.elapsedMilliseconds < 700) {
    w();
    runs++;
  }
  var best = 1 << 62;
  for (var r = 0; r < 40; r++) {
    final t = Stopwatch()..start();
    w();
    final us = t.elapsedMicroseconds;
    if (us < best) best = us;
  }
  print('${args[0]} ${(best * 1000 / n).toStringAsFixed(2)}');
}
