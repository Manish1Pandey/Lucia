// AOT host bench: the plainRow / collectionRow workloads of
// lucia-comparison/lib/bench, Lucia vs a copy of Flutter's ChangeNotifier.
import 'dart:async';
import 'package:lucia/lucia.dart';

mixin class ChangeNotifier  {
  int _count = 0;
  // The _listeners is intentionally set to a fixed-length _GrowableList instead
  // of const [].
  //
  // The const [] creates an instance of _ImmutableList which would be
  // different from fixed-length _GrowableList used elsewhere in this class.
  // keeping runtime type the same during the lifetime of this class lets the
  // compiler to infer concrete type for this property, and thus improves
  // performance.
  static final List<void Function()?> _emptyListeners = List<void Function()?>.filled(0, null);
  List<void Function()?> _listeners = _emptyListeners;
  int _notificationCallStackDepth = 0;
  int _reentrantlyRemovedListeners = 0;
  bool _debugDisposed = false;
  bool _debugCreationDispatched = false;
  // This is static and not an instance method because too many people try to
  // implement ChangeNotifier instead of extending it (and so it is too breaking
  // to add a method, especially for debug).
      bool get hasListeners => _count > 0;
        void addListener(void Function() listener) {

    if (_count == _listeners.length) {
      if (_count == 0) {
        _listeners = List<void Function()?>.filled(1, null);
      } else {
        final newListeners = List<void Function()?>.filled(_listeners.length * 2, null);
        for (var i = 0; i < _count; i++) {
          newListeners[i] = _listeners[i];
        }
        _listeners = newListeners;
      }
    }
    _listeners[_count++] = listener;
  }

  void _removeAt(int index) {
    // The list holding the listeners is not growable for performances reasons.
    // We still want to shrink this list if a lot of listeners have been added
    // and then removed outside a notifyListeners iteration.
    // We do this only when the real number of listeners is half the length
    // of our list.
    _count -= 1;
    if (_count * 2 <= _listeners.length) {
      final newListeners = List<void Function()?>.filled(_count, null);

      // Listeners before the index are at the same place.
      for (var i = 0; i < index; i++) {
        newListeners[i] = _listeners[i];
      }

      // Listeners after the index move towards the start of the list.
      for (var i = index; i < _count; i++) {
        newListeners[i] = _listeners[i + 1];
      }

      _listeners = newListeners;
    } else {
      // When there are more listeners than half the length of the list, we only
      // shift our listeners, so that we avoid to reallocate memory for the
      // whole list.
      for (var i = index; i < _count; i++) {
        _listeners[i] = _listeners[i + 1];
      }
      _listeners[_count] = null;
    }
  }
    void removeListener(void Function() listener) {
    // This method is allowed to be called on disposed instances for usability
    // reasons. Due to how our frame scheduling logic between render objects and
    // overlays, it is common that the owner of this instance would be disposed a
    // frame earlier than the listeners. Allowing calls to this method after it
    // is disposed makes it easier for listeners to properly clean up.
    for (var i = 0; i < _count; i++) {
      final void Function()? listenerAtIndex = _listeners[i];
      if (listenerAtIndex == listener) {
        if (_notificationCallStackDepth > 0) {
          // We don't resize the list during notifyListeners iterations
          // but we set to null, the listeners we want to remove. We will
          // effectively resize the list at the end of all notifyListeners
          // iterations.
          _listeners[i] = null;
          _reentrantlyRemovedListeners++;
        } else {
          // When we are outside the notifyListeners iterations we can
          // effectively shrink the list.
          _removeAt(i);
        }
        break;
      }
    }
  }
    void dispose() {
    _listeners = _emptyListeners;
    _count = 0;
  }
      @pragma('vm:notify-debugger-on-exception')
  void notifyListeners() {
    if (_count == 0) {
      return;
    }

    // To make sure that listeners removed during this iteration are not called,
    // we set them to null, but we don't shrink the list right away.
    // By doing this, we can continue to iterate on our list until it reaches
    // the last listener added before the call to this method.

    // To allow potential listeners to recursively call notifyListener, we track
    // the number of times this method is called in _notificationCallStackDepth.
    // Once every recursive iteration is finished (i.e. when _notificationCallStackDepth == 0),
    // we can safely shrink our list so that it will only contain not null
    // listeners.

    _notificationCallStackDepth++;

    final int end = _count;
    for (var i = 0; i < end; i++) {
      try {
        _listeners[i]?.call();
      } catch (exception, stack) {
        Zone.current.handleUncaughtError(exception, stack);
      }
    }

    _notificationCallStackDepth--;

    if (_notificationCallStackDepth == 0 && _reentrantlyRemovedListeners > 0) {
      // We really remove the listeners when all notifications are done.
      final int newLength = _count - _reentrantlyRemovedListeners;
      if (newLength * 2 <= _listeners.length) {
        // As in _removeAt, we only shrink the list when the real number of
        // listeners is half the length of our list.
        final newListeners = List<void Function()?>.filled(newLength, null);

        var newIndex = 0;
        for (var i = 0; i < _count; i++) {
          final void Function()? listener = _listeners[i];
          if (listener != null) {
            newListeners[newIndex++] = listener;
          }
        }

        _listeners = newListeners;
      } else {
        // Otherwise we put all the null references at the end.
        for (var i = 0; i < newLength; i += 1) {
          if (_listeners[i] == null) {
            // We swap this item with the next not null item.
            int swapIndex = i + 1;
            while (_listeners[swapIndex] == null) {
              swapIndex += 1;
            }
            _listeners[i] = _listeners[swapIndex];
            _listeners[swapIndex] = null;
          }
        }
      }

      _reentrantlyRemovedListeners = 0;
      _count = newLength;
    }
  }
}

class CounterModel with ChangeNotifier {
  int value = 0;
  void set(int v) {
    value = v;
    notifyListeners();
  }
}

// Flutter's ValueNotifier shape (generic).
class ValueNotifier<T> with ChangeNotifier {
  ValueNotifier(this._value);
  T _value;
  T get value => _value;
  set value(T v) {
    if (_value == v) return;
    _value = v;
    notifyListeners();
  }
}

class CounterModelEq with ChangeNotifier {
  int value = 0;
  void set(int v) {
    if (value == v) return;
    value = v;
    notifyListeners();
  }
}

class ItemsModel with ChangeNotifier {
  final items = List<int>.of(seed);
  void add(int v) {
    items.add(v);
    notifyListeners();
  }
}

const n = 200000;
const start = 10000;
final seed = List<int>.generate(start, (i) => i);
final ring = List<Object?>.filled(1024, null);

@pragma('vm:never-inline')
int createCell() {
  for (var i = 0; i < n; i++) {
    ring[i & 1023] = Cell<int>(i);
  }
  return ring.length;
}

@pragma('vm:never-inline')
int createCN() {
  for (var i = 0; i < n; i++) {
    final m = CounterModel();
    m.value = i;
    ring[i & 1023] = m;
  }
  return ring.length;
}

@pragma('vm:never-inline')
int createVN() {
  for (var i = 0; i < n; i++) {
    ring[i & 1023] = ValueNotifier<int>(i);
  }
  return ring.length;
}

@pragma('vm:never-inline')
int createLean() {
  for (var i = 0; i < n; i++) {
    ring[i & 1023] = LeanIntCell(i);
  }
  return ring.length;
}

@pragma('vm:never-inline')
int setLean() {
  final count = LeanIntCell(0);
  var sink = 0;
  count.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += count.value * 2;
  }
  return sink;
}

@pragma('vm:never-inline')
int setLeanAlways() {
  final count = LeanIntCell(0, alwaysNotify: true);
  var sink = 0;
  count.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += count.value * 2;
  }
  return sink;
}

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
int setvCell() {
  final count = Cell(0);
  var sink = 0;
  count.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.value = i;
    sink += count.value * 2;
  }
  return sink;
}

@pragma('vm:never-inline')
int setCN() {
  final model = CounterModel();
  var sink = 0;
  model.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    model.set(i);
    sink += model.value * 2;
  }
  return sink;
}

@pragma('vm:never-inline')
int setCNeq() {
  final model = CounterModelEq();
  var sink = 0;
  model.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    model.set(i);
    sink += model.value * 2;
  }
  return sink;
}

@pragma('vm:never-inline')
int setVN() {
  final model = ValueNotifier<int>(0);
  var sink = 0;
  model.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    model.value = i;
    sink += model.value * 2;
  }
  return sink;
}

// set2_*: the same loop with the listener counting into its own variable,
// so the listener and the loop do not form one store-load chain through a
// shared `sink` (the chain is a floor of about 15 cycles for every
// contender in set_*). Same work for every contender.
@pragma('vm:never-inline')
int set2Lean() {
  final count = LeanIntCell(0);
  var calls = 0, sink = 0;
  count.addListener(() => calls++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += count.value * 2;
  }
  return sink + calls;
}

@pragma('vm:never-inline')
int set2LeanAlways() {
  final count = LeanIntCell(0, alwaysNotify: true);
  var calls = 0, sink = 0;
  count.addListener(() => calls++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += count.value * 2;
  }
  return sink + calls;
}

@pragma('vm:never-inline')
int set2Cell() {
  final count = Cell(0);
  var calls = 0, sink = 0;
  count.addListener(() => calls++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += count.state * 2;
  }
  return sink + calls;
}

@pragma('vm:never-inline')
int set2CN() {
  final model = CounterModel();
  var calls = 0, sink = 0;
  model.addListener(() => calls++);
  for (var i = 1; i <= n; i++) {
    model.set(i);
    sink += model.value * 2;
  }
  return sink + calls;
}

@pragma('vm:never-inline')
int set2CNeq() {
  final model = CounterModelEq();
  var calls = 0, sink = 0;
  model.addListener(() => calls++);
  for (var i = 1; i <= n; i++) {
    model.set(i);
    sink += model.value * 2;
  }
  return sink + calls;
}

@pragma('vm:never-inline')
int set2VN() {
  final model = ValueNotifier<int>(0);
  var calls = 0, sink = 0;
  model.addListener(() => calls++);
  for (var i = 1; i <= n; i++) {
    model.value = i;
    sink += model.value * 2;
  }
  return sink + calls;
}

@pragma('vm:never-inline')
int appendCell() {
  var sink = 0;
  for (var r = 0; r < 20; r++) {
    final items = ListCell<int>(seed);
    items.addListener(() => sink++);
    for (var i = 0; i < 10000; i++) {
      items.add(i);
      sink += items.length;
    }
  }
  return sink;
}

@pragma('vm:never-inline')
int appendCN() {
  var sink = 0;
  for (var r = 0; r < 20; r++) {
    final model = ItemsModel();
    model.addListener(() => sink++);
    for (var i = 0; i < 10000; i++) {
      model.add(i);
      sink += model.items.length;
    }
  }
  return sink;
}


@pragma('vm:never-inline')
int appendInt() {
  var sink = 0;
  for (var r = 0; r < 20; r++) {
    final items = IntListCell(seed);
    items.addListener(() => sink++);
    for (var i = 0; i < 10000; i++) {
      items.add(i);
      sink += items.length;
    }
  }
  return sink;
}

// append2_*: the listener counts into its own variable (as set2_*), the
// same change for every contender.
@pragma('vm:never-inline')
int append2Cell() {
  var sink = 0, calls = 0;
  for (var r = 0; r < 20; r++) {
    final items = ListCell<int>(seed);
    items.addListener(() => calls++);
    for (var i = 0; i < 10000; i++) {
      items.add(i);
      sink += items.length;
    }
  }
  return sink + calls;
}

@pragma('vm:never-inline')
int append2Int() {
  var sink = 0, calls = 0;
  for (var r = 0; r < 20; r++) {
    final items = IntListCell(seed);
    items.addListener(() => calls++);
    for (var i = 0; i < 10000; i++) {
      items.add(i);
      sink += items.length;
    }
  }
  return sink + calls;
}

@pragma('vm:never-inline')
int append2CN() {
  var sink = 0, calls = 0;
  for (var r = 0; r < 20; r++) {
    final model = ItemsModel();
    model.addListener(() => calls++);
    for (var i = 0; i < 10000; i++) {
      model.add(i);
      sink += model.items.length;
    }
  }
  return sink + calls;
}

/// Uses the wider API so the compiler cannot specialise for this program.
void realism() {
  final names = ListCell<String>(['a']);
  final ratio = Cell<double>(1.5);
  final label = Cell<String>('x');
  final count = Cell<int>(0);
  final all = Derived(() => '${names.length} ${ratio.state} ${label.state} ${count.state}');
  all.addListener(() {});
  batch(() {
    names.add('b');
    ratio.set(2.5);
    label.set('y');
  });
  names.addListener(() {});
  label.select((s) => s.length);
  final obj = Cell<Object?>(null)..addListener(() {});
  obj.set(Object());
  final li = LeanIntCell(1)..addListener(() {});
  final ld = LeanDoubleCell(1.5);
  final lb = LeanBoolCell(false);
  final ls = LeanStringCell('a');
  final lo = LeanCell<Object?>(null, alwaysNotify: true);
  final lall = Derived(() => '${li.value} ${ld.value} ${lb.value} ${ls.value} ${lo.value}');
  lall.addListener(() {});
  batch(() {
    li.value = 2;
    ld.value = 2.5;
    lb.toggle();
  });
  ls.set('b');
  lo.notify();
  li.addListener(() {});
  li.select((v) => v.isEven);
  // Int lists: tracked, batched, many listeners, other mutators.
  final il = IntListCell([1, 2, 3]);
  final ilAll = Derived(() => '${il.length} ${il[0]}');
  ilAll.addListener(() {});
  batch(() {
    il.add(4);
    il[0] = 9;
  });
  il.addListener(() {});
  il.removeLast();
  il.insert(0, 7);
  final dl = ListCell<double>([1.0])..addListener(() {});
  dl.add(2.0);
  print('${lall.state} ${ilAll.state} ${dl.length}');
  ring[2] = li;
  ring[3] = LeanIntCell(5, alwaysNotify: true)..set(5);
  ring[4] = il;
  ring[0] = ValueNotifier<String>('q');
  ring[1] = obj;
  print(all.state);
}

void main(List<String> args) {
  realism();
  final all = <String, int Function()>{
    'create_Lucia': createCell,
    'create_ChangeNotifier': createCN,
    'create_ValueNotifier': createVN,
    'create_LuciaLean': createLean,
    'set_LuciaLean': setLean,
    'set_LuciaLeanAlways': setLeanAlways,
    'set2_LuciaLean': set2Lean,
    'set2_LuciaLeanAlways': set2LeanAlways,
    'set2_Lucia': set2Cell,
    'set2_ChangeNotifier': set2CN,
    'set2_CNeq': set2CNeq,
    'set2_ValueNotifier': set2VN,
    'set_Lucia': setCell,
    'setv_Lucia': setvCell,
    'set_ChangeNotifier': setCN,
    'set_CNeq': setCNeq,
    'set_ValueNotifier': setVN,
    'append_Lucia': appendCell,
    'append_LuciaInt': appendInt,
    'append_ChangeNotifier': appendCN,
    'append2_Lucia': append2Cell,
    'append2_LuciaInt': append2Int,
    'append2_ChangeNotifier': append2CN,
  };
  final w = all[args[0]]!;
  // append ops are 20 x 10000 = n as well.
  if (args.length > 1) {
    var s = 0;
    for (var r = 0; r < int.parse(args[1]); r++) {
      s += w();
    }
    if (s == 42) print(s);
    return;
  }
  final warm = Stopwatch()..start();
  var runs = 0;
  while (runs < 30 || warm.elapsedMilliseconds < 700) {
    w();
    runs++;
  }
  var best = 1 << 62;
  for (var r = 0; r < 60; r++) {
    final t = Stopwatch()..start();
    w();
    final us = t.elapsedMicroseconds;
    if (us < best) best = us;
  }
  print('${args[0]} ${(best * 1000 / n).toStringAsFixed(2)}');
}
