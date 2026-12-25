// Regression tests: a clearPersisted() that fails on an old store or
// collection cell instance must not write that instance's old value over a
// newer save of the same persistKey by another instance.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

/// A storage whose deletes and clears wait for [failDeletes] to fail them.
final class _SlowFailing implements LuciaStorage, ClearableStorage {
  final values = <String, Object?>{};
  final _waiting = <Completer<void>>[];

  @override
  Object? read(String key) => values[key];
  @override
  Future<void> write(String key, Object? value) async => values[key] = value;
  @override
  Future<void> delete(String key) {
    final c = Completer<void>();
    _waiting.add(c);
    return c.future;
  }

  @override
  Future<void> clear() {
    final c = Completer<void>();
    _waiting.add(c);
    return c.future;
  }

  void failDeletes() {
    for (final c in _waiting) {
      c.completeError(StateError('delete failed'));
    }
    _waiting.clear();
  }
}

final class _Counter extends Store<int> with Persist<int> {
  _Counter() : super(0);
  @override
  String get persistKey => 'failedclear.counter';
  @override
  Object? toJson(int s) => s;
  @override
  int fromJson(Object? j) => j as int;
}

Future<void> _turn() => Future<void>.delayed(Duration.zero);

void main() {
  late _SlowFailing storage;
  setUp(() => Lucia.storage = storage = _SlowFailing());
  tearDown(() => Lucia.storage = null);

  test('store: old instance clear fails after a newer instance saved',
      () async {
    final a = _Counter();
    a.state;
    a.set(6);
    final cleared = a.clearPersisted();
    a.dispose();
    final b = _Counter();
    expect(b.state, 0);
    b.set(9);
    await _turn();
    expect(storage.read('failedclear.counter'), 9);
    storage.failDeletes();
    await expectLater(cleared, throwsStateError);
    await _turn();
    expect(b.state, 9);
    expect(storage.read('failedclear.counter'), 9);
  });

  test('store: Lucia.clearPersisted fails after a newer instance saved',
      () async {
    final a = _Counter();
    a.state;
    a.set(6);
    final cleared = Lucia.clearPersisted();
    a.dispose();
    final b = _Counter();
    b.state;
    b.set(9);
    await _turn();
    storage.failDeletes();
    await expectLater(cleared, throwsStateError);
    await _turn();
    expect(storage.read('failedclear.counter'), 9);
  });

  test('ListCell: old cell clear fails after a newer cell saved', () async {
    final a = ListCell<int>.persisted('failedclear.list', initial: []);
    a.add(1);
    a.add(2);
    final cleared = a.clearPersisted();
    a.dispose();
    final b = ListCell<int>.persisted('failedclear.list', initial: []);
    b.length;
    b.addAll([1, 7]);
    await _turn();
    storage.failDeletes();
    await expectLater(cleared, throwsStateError);
    await _turn();
    expect(b, [1, 7]);
    expect(storage.read('failedclear.list'), [1, 7]);
  });

  test('the same instance still gets its value back when no newer save',
      () async {
    final a = _Counter();
    a.state;
    a.set(6);
    final cleared = a.clearPersisted();
    await _turn();
    storage.failDeletes();
    await expectLater(cleared, throwsStateError);
    await _turn();
    expect(storage.read('failedclear.counter'), 6);
  });
}
