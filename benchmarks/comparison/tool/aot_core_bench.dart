// AOT host bench (dart compile exe): the plainRow / collectionRow workloads of
// lib/bench, Lucia vs a copy of Flutter's ChangeNotifier (device rows 15, 16).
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

const n = 200000;

int luciaPlain() {
  final count = Cell(0);
  var sink = 0;
  count.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    count.set(i);
    sink += count.state * 2;
  }
  return sink;
}

int providerPlain() {
  final model = CounterModel();
  var sink = 0;
  model.addListener(() => sink++);
  for (var i = 1; i <= n; i++) {
    model.set(i);
    sink += model.value * 2;
  }
  model.dispose();
  return sink;
}

const start = 10000;
const m = 10000;
final seed = List<int>.generate(start, (i) => i);

class ItemsModel with ChangeNotifier {
  final items = List<int>.of(seed);
  void add(int v) {
    items.add(v);
    notifyListeners();
  }
}

int luciaList() {
  final items = ListCell<int>(seed);
  var sink = 0;
  items.addListener(() => sink++);
  for (var i = 0; i < m; i++) {
    items.add(i);
    sink += items.length;
  }
  return sink;
}

int providerList() {
  final model = ItemsModel();
  var sink = 0;
  model.addListener(() => sink++);
  for (var i = 0; i < m; i++) {
    model.add(i);
    sink += model.items.length;
  }
  model.dispose();
  return sink;
}

/// Uses the rest of the API the way an app does, so the AOT compiler
/// cannot specialise the measured code for this one program (as it cannot
/// in a real app): other element types, trackers, batches.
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
  print(all.state);
}

void main(List<String> args) {
  realism();
  if (args.isNotEmpty) {
    final reps = int.parse(args[1]);
    final w = {'plain_LuciaCell': luciaPlain, 'plain_ChangeNotifier': providerPlain, 'append_LuciaListCell': luciaList, 'append_ChangeNotifier': providerList}[args[0]]!;
    var sink = 0;
    for (var r = 0; r < reps; r++) {
      sink += w();
    }
    if (sink == 42) print(sink);
    return;
  }
  final work = [
    ('plain_LuciaCell', luciaPlain, n),
    ('plain_ChangeNotifier', providerPlain, n),
    ('append_LuciaListCell', luciaList, m),
    ('append_ChangeNotifier', providerList, m),
  ];
  // Same warm-up for all: at least 20 runs and at least 0.5 s each.
  for (final (_, run, _) in work) {
    final warm = Stopwatch()..start();
    var runs = 0;
    while (runs < 20 || warm.elapsedMilliseconds < 500) {
      run();
      runs++;
    }
  }
  final best = List<int>.filled(work.length, 1 << 62);
  for (var round = 0; round < 25; round++) {
    for (var w = 0; w < work.length; w++) {
      final t = Stopwatch()..start();
      work[w].$2();
      final us = t.elapsedMicroseconds;
      if (us < best[w]) best[w] = us;
    }
  }
  for (var w = 0; w < work.length; w++) {
    print('${work[w].$1} ${(best[w] * 1000 / work[w].$3).toStringAsFixed(2)}');
  }
}
