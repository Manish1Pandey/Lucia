// Host microbenchmark: µs per "notify -> rebuild one watching widget".
//
// Each library shows one number in a Text inside its own watching widget.
// One step = change the value, then `tester.pump()` (one frame). A run is
// [steps] steps. Every library gets the same warm-up (at least 20 runs and
// at least 0.5 s), then 5 measured runs; the median is reported.
//
// Run: flutter test test/watch_rebuild_bench_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart' as lucia;
import 'package:flutter_mobx/flutter_mobx.dart' as mobx_flutter;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' as getx;
import 'package:mobx/mobx.dart' as mobx;
import 'package:provider/provider.dart' as provider;
import 'package:signals_flutter/signals_flutter.dart' as signals;

const int steps = 200;

/// One contender: the widget to pump and the change to make per step.
final class Contender {
  Contender(this.widget, this.change, {this.dispose});
  final Widget widget;
  final void Function() change;
  final void Function()? dispose;
}

Widget _host(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

// ---------------------------------------------------------------- counter

/// Floor: a plain StatefulWidget calling setState, no library.
class _Plain extends StatefulWidget {
  const _Plain(this.box);
  final _PlainBox box;
  @override
  State<_Plain> createState() => _PlainState();
}

final class _PlainBox {
  int value = 0;
  void Function()? bump;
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

Contender plainCounter() {
  final box = _PlainBox();
  return Contender(_host(_Plain(box)), () => box.bump!());
}

Contender luciaScopeCounter() {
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
}

Contender luciaDirectCounter() {
  final cell = lucia.Cell(0);
  return Contender(
    _host(lucia.Watch((_) => Text('${cell.state}'))),
    () => cell.set(cell.peek + 1),
    dispose: cell.dispose,
  );
}

Contender getxCounter() {
  final count = getx.RxInt(0);
  return Contender(
    _host(getx.Obx(() => Text('${count.value}'))),
    () => count.value++,
    dispose: count.close,
  );
}

class _Counter extends ChangeNotifier {
  int value = 0;
  void increment() {
    value++;
    notifyListeners();
  }
}

Contender providerConsumerCounter() {
  final counter = _Counter();
  return Contender(
    _host(
      provider.ChangeNotifierProvider<_Counter>.value(
        value: counter,
        child: provider.Consumer<_Counter>(
          builder: (_, c, _) => Text('${c.value}'),
        ),
      ),
    ),
    counter.increment,
  );
}

Contender providerWatchCounter() {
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
}

Contender signalsCounter() {
  final count = signals.signal(0);
  return Contender(
    _host(signals.Watch((_) => Text('${count.value}'))),
    () => count.value++,
    dispose: count.dispose,
  );
}

Contender mobxCounter() {
  final count = mobx.Observable(0);
  final increment = mobx.Action(() => count.value++);
  return Contender(
    _host(mobx_flutter.Observer(builder: (_) => Text('${count.value}'))),
    increment.call,
  );
}

// ------------------------------------------------- list add (shop "Add")

Contender luciaScopeList() {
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
}

Contender getxList() {
  final cart = getx.RxList<int>(<int>[]);
  return Contender(
    _host(getx.Obx(() => Text('${cart.length}'))),
    () => cart.add(1),
    dispose: cart.close,
  );
}

class _Cart extends ChangeNotifier {
  final List<int> items = [];
  void add(int item) {
    items.add(item);
    notifyListeners();
  }
}

Contender providerList() {
  final cart = _Cart();
  return Contender(
    _host(
      provider.ChangeNotifierProvider<_Cart>.value(
        value: cart,
        child: provider.Consumer<_Cart>(
          builder: (_, c, _) => Text('${c.items.length}'),
        ),
      ),
    ),
    () => cart.add(1),
  );
}

Contender signalsList() {
  final cart = signals.listSignal<int>([]);
  return Contender(
    _host(signals.Watch((_) => Text('${cart.length}'))),
    () => cart.add(1),
    dispose: cart.dispose,
  );
}

Contender mobxList() {
  final cart = mobx.ObservableList<int>();
  final add = mobx.Action(() => cart.add(1));
  return Contender(
    _host(mobx_flutter.Observer(builder: (_) => Text('${cart.length}'))),
    add.call,
  );
}

// ------------------------------------------------------------------ runner

Future<int> _run(WidgetTester tester, Contender c) async {
  final timer = Stopwatch()..start();
  for (var i = 0; i < steps; i++) {
    c.change();
    await tester.pump();
  }
  return timer.elapsedMicroseconds;
}

void main() {
  final results = <String, Map<String, double>>{};

  final rows = <String, Map<String, Contender Function()>>{
    'counter': {
      'flutter setState (floor)': plainCounter,
      'lucia (Scope + context.of)': luciaScopeCounter,
      'lucia (direct)': luciaDirectCounter,
      'getx Obx': getxCounter,
      'provider Consumer': providerConsumerCounter,
      'provider context.watch': providerWatchCounter,
      'signals Watch': signalsCounter,
      'mobx Observer': mobxCounter,
    },
    'list add': {
      'flutter setState (floor)': plainCounter,
      'lucia (Scope + context.of)': luciaScopeList,
      'getx Obx': getxList,
      'provider Consumer': providerList,
      'signals Watch': signalsList,
      'mobx Observer': mobxList,
    },
  };

  for (final MapEntry(key: row, value: contenders) in rows.entries) {
    for (final MapEntry(key: name, value: make) in contenders.entries) {
      testWidgets('$row: $name', (tester) async {
        final c = make();
        await tester.pumpWidget(c.widget);
        // Warm-up: at least 20 runs and at least 0.5 s.
        final warm = Stopwatch()..start();
        var warmRuns = 0;
        while (warmRuns < 20 || warm.elapsedMilliseconds < 500) {
          await _run(tester, c);
          warmRuns++;
        }
        final times = <int>[];
        for (var i = 0; i < 5; i++) {
          times.add(await _run(tester, c));
        }
        times.sort();
        final us = times[2] / steps;
        (results[row] ??= {})[name] = double.parse(us.toStringAsFixed(2));
        // ignore: avoid_print
        print('WATCH $row | $name | ${us.toStringAsFixed(2)} us/rebuild');
        await tester.pumpWidget(const SizedBox());
        c.dispose?.call();
      }, timeout: const Timeout(Duration(minutes: 5)));
    }
  }

  tearDownAll(() {
    Directory('results').createSync();
    File('results/watch_rebuild_bench.json').writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(results),
    );
  });
}
