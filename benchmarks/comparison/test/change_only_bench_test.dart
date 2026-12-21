// Pure-Dart "change -> notify -> markNeedsBuild" cost for one watching
// widget: only the change call is timed, the pump (build/layout/paint) is not.
// Also times the store alone (set with a no-op listener) to split the cost
// between the store and the widget glue.
// Run: flutter test test/change_only_bench_test.dart --dart-define=REPS=20000
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart' as lucia;
import 'package:flutter_mobx/flutter_mobx.dart' as mobx_flutter;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' as getx;
import 'package:mobx/mobx.dart' as mobx;
import 'package:signals_flutter/signals_flutter.dart' as signals;

const int reps = int.fromEnvironment('REPS', defaultValue: 20000);

Widget _host(Widget c) =>
    Directionality(textDirection: TextDirection.ltr, child: c);

double _median(List<double> v) => ([...v]..sort())[v.length ~/ 2];

void main() {
  final cases = <String, ({Widget? w, void Function() change})>{};
  cases['lucia Watch'] = () {
    final c = lucia.Cell(0);
    return (w: lucia.Watch((_) => Text('${c.state}')), change: () => c.set(c.peek + 1));
  }();
  cases['getx Obx'] = () {
    final c = getx.RxInt(0);
    return (w: getx.Obx(() => Text('${c.value}')), change: () => c.value++);
  }();
  cases['signals Watch'] = () {
    final c = signals.signal(0);
    return (w: signals.Watch((_) => Text('${c.value}')), change: () => c.value++);
  }();
  cases['mobx Observer'] = () {
    final c = mobx.Observable(0);
    final a = mobx.Action(() => c.value++);
    return (w: mobx_flutter.Observer(builder: (_) => Text('${c.value}')), change: a.call);
  }();
  // Store alone: a no-op listener, no widget.
  cases['lucia store only'] = () {
    final c = lucia.Cell(0)..addListener(() {});
    return (w: null, change: () => c.set(c.peek + 1));
  }();
  cases['getx store only'] = () {
    final c = getx.RxInt(0);
    c.listen((_) {});
    return (w: null, change: () => c.value++);
  }();

  for (final e in cases.entries) {
    testWidgets(e.key, (tester) async {
      if (e.value.w != null) await tester.pumpWidget(_host(e.value.w!));
      final ch = e.value.change;
      for (var i = 0; i < 2000; i++) {
        ch();
        if (e.value.w != null) await tester.pump();
      }
      final runs = <double>[];
      for (var r = 0; r < 7; r++) {
        final sw = Stopwatch();
        for (var i = 0; i < reps; i++) {
          sw.start();
          ch();
          sw.stop();
          if (e.value.w != null) await tester.pump();
        }
        runs.add(sw.elapsedMicroseconds * 1000 / reps);
      }
      // ignore: avoid_print
      print('CHG ${e.key} | min=${([...runs]..sort()).first.toStringAsFixed(0)}ns median=${_median(runs).toStringAsFixed(0)}ns');
    });
  }
}
