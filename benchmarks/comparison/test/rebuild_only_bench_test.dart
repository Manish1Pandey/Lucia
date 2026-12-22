// Build-phase-only microbenchmark: ns per "change -> notify -> rebuild one
// watching widget", with the frame's layout/paint/compositing left out.
//
// Each step makes one change, then runs `BuildOwner.buildScope` on the root
// (exactly the build phase of a frame: the dirty element rebuilds and
// updates its Text child). The pump floor (~50 µs of layout, paint and
// frame bookkeeping, the same for every library) is not in the number, so
// what is left is the library's own notify + rebuild glue plus the Text
// update every contender shares.
//
// Rounds are interleaved (A B C ... A B C ...) so drift hits every
// contender alike; the median of [rounds] rounds is reported.
//
// Run: flutter test test/rebuild_only_bench_test.dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart' as lucia;
import 'package:flutter_mobx/flutter_mobx.dart' as mobx_flutter;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' as getx;
import 'package:mobx/mobx.dart' as mobx;
import 'package:provider/provider.dart' as provider;
import 'package:signals_flutter/signals_flutter.dart' as signals;

const int steps = int.fromEnvironment('STEPS', defaultValue: 20000);
const int rounds = int.fromEnvironment('ROUNDS', defaultValue: 9);

final class Contender {
  Contender(this.widget, this.change);
  final Widget widget;
  final void Function() change;
}

Widget _host(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

final class _Box {
  int value = 0;
  void Function()? bump;
}

class _Plain extends StatefulWidget {
  const _Plain(this.box);
  final _Box box;
  @override
  State<_Plain> createState() => _PlainState();
}

class _PlainState extends State<_Plain> {
  @override
  void initState() {
    super.initState();
    widget.box.bump = () => setState(() => widget.box.value++);
  }

  @override
  Widget build(BuildContext context) => Text('${widget.box.value}');
}

class _Counter extends ChangeNotifier {
  int value = 0;
  void increment() {
    value++;
    notifyListeners();
  }
}

class _Total extends lucia.WatchWidget {
  const _Total(this.cell);
  final lucia.Cell<int> cell;
  @override
  Widget build(BuildContext context) => Text('${cell.state}');
}

Map<String, Contender Function()> contenders() => {
  'setState (floor)': () {
    final box = _Box();
    return Contender(_host(_Plain(box)), () => box.bump!());
  },
  'lucia Watch (direct)': () {
    final cell = lucia.Cell(0);
    return Contender(
      _host(lucia.Watch((_) => Text('${cell.state}'))),
      () => cell.set(cell.peek + 1),
    );
  },
  'lucia WatchWidget': () {
    final cell = lucia.Cell(0);
    return Contender(_host(_Total(cell)), () => cell.set(cell.peek + 1));
  },
  'lucia Scope + context.of': () {
    late lucia.Cell<int> cell;
    return Contender(
      _host(
        lucia.Scope(
          create: [() => cell = lucia.Cell(0)],
          child: lucia.Watch(
            (context) => Text('${context.of<lucia.Cell<int>>().state}'),
          ),
        ),
      ),
      () => cell.set(cell.peek + 1),
    );
  },
  'lucia list add (Scope)': () {
    late lucia.ListCell<int> cart;
    return Contender(
      _host(
        lucia.Scope(
          create: [() => cart = lucia.ListCell<int>()],
          child: lucia.Watch(
            (context) => Text('${context.of<lucia.ListCell<int>>().length}'),
          ),
        ),
      ),
      () => cart.add(1),
    );
  },
  // Opt-in no-rebuild text: the change itself puts the string into the
  // RenderParagraph (the same `text` setter every Text update ends in), so
  // its whole cost is inside `change()`; buildScope finds nothing dirty.
  'lucia WatchText': () {
    final cell = lucia.Cell(0);
    return Contender(
      _host(lucia.WatchText(() => '${cell.state}')),
      () => cell.set(cell.peek + 1),
    );
  },
  'lucia WatchText list add': () {
    final cart = lucia.ListCell<int>();
    return Contender(
      _host(lucia.WatchText(() => '${cart.length}')),
      () => cart.add(1),
    );
  },
  'getx Obx': () {
    final count = getx.RxInt(0);
    return Contender(
      _host(getx.Obx(() => Text('${count.value}'))),
      () => count.value++,
    );
  },
  'getx list add': () {
    final cart = getx.RxList<int>(<int>[]);
    return Contender(
      _host(getx.Obx(() => Text('${cart.length}'))),
      () => cart.add(1),
    );
  },
  'provider context.watch': () {
    final counter = _Counter();
    return Contender(
      _host(
        provider.ChangeNotifierProvider<_Counter>.value(
          value: counter,
          child: Builder(
            builder: (context) => Text('${context.watch<_Counter>().value}'),
          ),
        ),
      ),
      counter.increment,
    );
  },
  'signals Watch': () {
    final count = signals.signal(0);
    return Contender(
      _host(signals.Watch((_) => Text('${count.value}'))),
      () => count.value++,
    );
  },
  'mobx Observer': () {
    final count = mobx.Observable(0);
    final increment = mobx.Action(() => count.value++);
    return Contender(
      _host(mobx_flutter.Observer(builder: (_) => Text('${count.value}'))),
      increment.call,
    );
  },
};

void main() {
  testWidgets('rebuild only (build phase)', (tester) async {
    final makers = contenders();
    final names = makers.keys.toList();
    final cs = [for (final n in names) makers[n]!()];
    // One host per contender, all mounted side by side, so rounds can be
    // interleaved without remounting.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(children: [for (final c in cs) c.widget]),
      ),
    );
    final owner = tester.binding.buildOwner!;
    final root = tester.binding.rootElement!;
    final times = <String, List<double>>{for (final n in names) n: []};

    void runOne(Contender c, int count) {
      for (var i = 0; i < count; i++) {
        c.change();
        owner.buildScope(root);
      }
    }

    // Warm-up.
    for (final c in cs) {
      runOne(c, steps ~/ 2);
    }
    await tester.pump();
    for (var r = 0; r < rounds; r++) {
      for (var k = 0; k < cs.length; k++) {
        final sw = Stopwatch()..start();
        runOne(cs[k], steps);
        sw.stop();
        times[names[k]]!.add(sw.elapsedMicroseconds * 1000 / steps);
      }
      // Lay out once per round so render objects do not pile up work.
      await tester.pump();
    }
    for (final n in names) {
      final v = [...times[n]!]..sort();
      // ignore: avoid_print
      print(
        'RB $n | median=${v[v.length ~/ 2].toStringAsFixed(0)}ns '
        'min=${v.first.toStringAsFixed(0)}ns',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
