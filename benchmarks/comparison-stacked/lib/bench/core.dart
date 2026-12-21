// State-only speed, 200 000 updates with one listener attached, no widgets.
// The Lucia rows are copied unchanged from ../comparison/lib/bench/core.dart.
//   plain:   each library's basic state holder; the derived value (count * 2)
//            is computed by hand.
//   derived: a tracked derived value that recomputes by itself. stacked has
//            none (ReactiveValue.proxy is a plain getter, not tracked), so '-'.
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:stacked/stacked.dart';

const n = 200000;

Future<int> lucia() async {
  // derived
  final count = Cell(0);
  final doubled = Derived(() => count.state * 2);
  var sink = 0;
  doubled.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += doubled.state;
  }
  return sink;
}

// ---- plain row: basic holder + listener, derived value by hand ----

Future<int> luciaPlain() async {
  final count = Cell(0);
  var sink = 0;
  count.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += count.state * 2;
  }
  return sink;
}

/// stacked's view-model holder: BaseViewModel (a ChangeNotifier).
class CounterViewModel extends BaseViewModel {
  int value = 0;
  void set(int v) {
    value = v;
    notifyListeners();
  }
}

Future<int> stackedPlain() async {
  final model = CounterViewModel();
  var sink = 0;
  model.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    model.set(i);
    sink += model.value * 2; // no derived values in stacked: computed by hand
  }
  model.dispose();
  return sink;
}

/// stacked's service-side holder: ReactiveValue (stream based, so listeners
/// run asynchronously; its stream also replays the current value once).
Future<int> stackedReactiveValue() async {
  final count = ReactiveValue<int>(0);
  var sink = 0;
  final sub = count.listen((_) => sink++);
  for (var i = 1; i <= n; i++) {
    count.value = i;
    sink += count.value * 2;
  }
  await Future<void>.delayed(Duration.zero); // deliver queued stream events
  await sub.cancel();
  return sink;
}

final plainRow = <String, Future<int> Function()>{
  'Lucia': luciaPlain,
  'stacked': stackedPlain,
  'stacked ReactiveValue': stackedReactiveValue,
};

final derivedRow = <String, Future<int> Function()>{'Lucia': lucia};
