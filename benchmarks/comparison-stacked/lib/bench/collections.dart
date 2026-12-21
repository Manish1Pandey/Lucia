// Collections: a list of 10,000 items, then 10,000 appends, one listener,
// the length read after each append. The Lucia row is copied unchanged from
// ../comparison/lib/bench/collections.dart.
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:stacked/stacked.dart';

const start = 10000;
const n = 10000;
final seed = List<int>.generate(start, (i) => i);

Future<int> lucia() async {
  final items = ListCell<int>(seed);
  var sink = 0;
  items.addListener(() => sink++);
  for (var i = 0; i < n; i++) {
    items.add(i);
    sink += items.length;
  }
  return sink;
}

/// stacked's view-model way: a mutable list in a BaseViewModel.
class ItemsViewModel extends BaseViewModel {
  final items = List<int>.of(seed);
  void add(int v) {
    items.add(v);
    notifyListeners();
  }
}

Future<int> stacked() async {
  final model = ItemsViewModel();
  var sink = 0;
  model.addListener(() => sink++);
  for (var i = 0; i < n; i++) {
    model.add(i);
    sink += model.items.length;
  }
  model.dispose();
  return sink;
}

/// stacked's service-side list: ReactiveList (stream based, asynchronous).
/// ReactiveList.of leaves its change stream unset in stacked 3.5.0, so
/// .from is used.
Future<int> stackedReactiveList() async {
  final items = ReactiveList<int>.from(seed);
  var sink = 0;
  final sub = items.onChange.listen((_) => sink++);
  for (var i = 0; i < n; i++) {
    items.add(i);
    sink += items.length;
  }
  await Future<void>.delayed(Duration.zero); // deliver queued stream events
  await sub.cancel();
  return sink;
}

final collectionRow = <String, Future<int> Function()>{
  'Lucia': lucia,
  'stacked': stacked,
  'stacked ReactiveList': stackedReactiveList,
};

/// The listener-call check: sum of lengths start+1 .. start+n.
const collectionLengths = n * start + n * (n + 1) ~/ 2;
