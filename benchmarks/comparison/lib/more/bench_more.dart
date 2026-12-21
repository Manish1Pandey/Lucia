// The same three state-only rows as lib/bench/core.dart and
// lib/bench/collections.dart, for the libraries added in lib/more/.
//   plain:      200 000 updates, one listener, value * 2 computed by hand.
//   derived:    200 000 updates, one listener on a tracked derived value
//               (only solidart and state_beacon have one; Flutter and
//               get_it/watch_it do not).
//   collection: a 10 000-item list, 10 000 appends, one listener, the length
//               read after each append. Each library's idiomatic list:
//               solidart ListSignal and state_beacon Beacon.list change in
//               place; a ValueNotifier only notifies on a new value, so the
//               Flutter and get_it rows copy the list (like Riverpod/BLoC).
// get_it is a service locator and watch_it only works inside widgets, so the
// get_it rows use a ValueNotifier looked up with di<T>() on every update, the
// way app code reaches it.
// state_beacon runs its listeners from a scheduler (a microtask by default),
// so 200 000 synchronous updates would reach the listener once. Its rows call
// BeaconScheduler.flush() after each update so the listener runs every time,
// like everyone else; the "(batched)" rows show the default behaviour.
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_solidart/flutter_solidart.dart' as sol;
import 'package:get_it/get_it.dart';
import 'package:state_beacon/state_beacon.dart';

import '../bench/collections.dart' as coll;
import '../bench/core.dart' as core;

const n = core.n;

Future<int> flutterPlain() async {
  final count = ValueNotifier(0);
  var sink = 0;
  count.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.value = i;
    sink += count.value * 2;
  }
  count.dispose();
  return sink;
}

Future<int> getItPlain() async {
  final di = GetIt.asNewInstance()..registerSingleton(ValueNotifier(0));
  var sink = 0;
  di<ValueNotifier<int>>().addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    final count = di<ValueNotifier<int>>()..value = i;
    sink += count.value * 2;
  }
  await di.reset();
  return sink;
}

Future<int> solidartPlain() async {
  final count = sol.Signal(0);
  var sink = -1; // an effect also runs once when created; not an update
  final effect = sol.Effect(() {
    count.value;
    sink++;
  });
  for (var i = 1; i <= n; i++) {
    count.value = i;
    sink += count.value * 2;
  }
  effect.dispose();
  count.dispose();
  return sink;
}

Future<int> solidartDerived() async {
  final count = sol.Signal(0);
  final doubled = sol.Computed(() => count.value * 2);
  var sink = -1;
  final effect = sol.Effect(() {
    doubled.value;
    sink++;
  });
  for (var i = 1; i <= n; i++) {
    count.value = i;
    sink += doubled.value;
  }
  effect.dispose();
  doubled.dispose();
  count.dispose();
  return sink;
}

Future<int> beaconPlain() async {
  final count = Beacon.writable(0);
  var sink = 0;
  final unsub = count.subscribe((_) => sink++, startNow: false);
  for (var i = 1; i <= n; i++) {
    count.value = i;
    BeaconScheduler.flush();
    sink += count.value * 2;
  }
  unsub();
  count.dispose();
  return sink;
}

Future<int> beaconDerived() async {
  final count = Beacon.writable(0);
  final doubled = Beacon.derived(() => count.value * 2);
  var sink = 0;
  final unsub = doubled.subscribe((_) => sink++, startNow: false);
  for (var i = 1; i <= n; i++) {
    count.value = i;
    BeaconScheduler.flush();
    sink += doubled.value;
  }
  unsub();
  doubled.dispose();
  count.dispose();
  return sink;
}

Future<int> beaconPlainBatched() async {
  final count = Beacon.writable(0);
  var sink = 0;
  final unsub = count.subscribe((_) => sink++, startNow: false);
  for (var i = 1; i <= n; i++) {
    count.value = i;
    sink += count.value * 2;
  }
  await Future<void>.delayed(Duration.zero);
  unsub();
  count.dispose();
  return sink;
}

/// Each library's basic holder, value computed by hand.
final plainRow = <String, Future<int> Function()>{
  'Lucia': core.plainRow['Lucia']!,
  'get_it + watch_it': getItPlain,
  'solidart': solidartPlain,
  'state_beacon': beaconPlain,
  'state_beacon (batched)': beaconPlainBatched,
  'Flutter (ValueNotifier)': flutterPlain,
};

/// Tracked derived values: only the libraries that have them.
final derivedRow = <String, Future<int> Function()>{
  'Lucia': core.derivedRow['Lucia']!,
  'solidart': solidartDerived,
  'state_beacon': beaconDerived,
};

// ---- collections ----

Future<int> flutterList() async {
  final items = ValueNotifier(coll.seed);
  var sink = 0;
  items.addListener(() => sink++);
  for (var i = 0; i < coll.n; i++) {
    items.value = [...items.value, i];
    sink += items.value.length;
  }
  items.dispose();
  return sink;
}

Future<int> getItList() async {
  final di = GetIt.asNewInstance()..registerSingleton(ValueNotifier(coll.seed));
  var sink = 0;
  di<ValueNotifier<List<int>>>().addListener(() => sink++);
  for (var i = 0; i < coll.n; i++) {
    final items = di<ValueNotifier<List<int>>>();
    items.value = [...items.value, i];
    sink += items.value.length;
  }
  await di.reset();
  return sink;
}

Future<int> solidartList() async {
  final items = sol.ListSignal<int>(coll.seed);
  var sink = -1; // the effect runs once when created
  final effect = sol.Effect(() {
    items.length;
    sink++;
  });
  for (var i = 0; i < coll.n; i++) {
    items.add(i);
    sink += items.length;
  }
  effect.dispose();
  items.dispose();
  return sink;
}

Future<int> beaconList() async {
  final items = Beacon.list<int>(List<int>.of(coll.seed));
  var sink = 0;
  final unsub = items.subscribe((_) => sink++, startNow: false);
  for (var i = 0; i < coll.n; i++) {
    items.add(i);
    BeaconScheduler.flush();
    sink += items.value.length;
  }
  unsub();
  items.dispose();
  return sink;
}

/// Each library's idiomatic list.
final collectionRow = <String, Future<int> Function()>{
  'Lucia': coll.collectionRow['Lucia']!,
  'get_it + watch_it': getItList,
  'solidart': solidartList,
  'state_beacon': beaconList,
  'Flutter (ValueNotifier)': flutterList,
};
