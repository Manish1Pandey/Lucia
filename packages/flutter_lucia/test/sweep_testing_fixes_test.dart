import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

class _Rec extends LuciaObserver {
  final events = <String>[];
  @override
  void onCreate(Readable<Object?> store) => events.add('create');
  @override
  void onAction(Readable<Object?>? store, String name, Object? data) =>
      events.add('action:$name');
  @override
  void onDispose(Readable<Object?> store) => events.add('dispose');
  @override
  void onTransition(Transition<Object?> t) => events.add('transition');
}

class _Counter extends Store<int> {
  _Counter() : super(0);
  void inc() => action('inc', () => set(state + 1));
}

void main() {
  group('runStoreTest keeps the app observer informed', () {
    test('onCreate, onAction, onTransition and onDispose reach it', () async {
      final rec = _Rec();
      Lucia.observer = rec;
      addTearDown(() => Lucia.observer = null);
      await runStoreTest<_Counter>(
        build: _Counter.new,
        act: (s) => s.inc(),
        expect: [1],
      );
      expect(rec.events, ['create', 'action:inc', 'transition', 'dispose']);
      expect(Lucia.observer, same(rec));
    });
  });

  group('isAsyncData / isAsyncError with an explicit null', () {
    test('isAsyncData(null) matches only null data', () {
      expect(const AsyncData<String?>(null), isAsyncData(null));
      expect(const AsyncData<String?>('x'), isNot(isAsyncData(null)));
      expect(AsyncCell<String?>.data('x'), isNot(isAsyncData(null)));
      expect(AsyncCell<String?>.data(null), isAsyncData(null));
    });

    test('isAsyncData() with no argument still matches any data', () {
      expect(const AsyncData<String?>('x'), isAsyncData());
      expect(const AsyncData<String?>(null), isAsyncData());
      expect(const AsyncLoading<String?>(), isNot(isAsyncData()));
    });

    test('isAsyncError(null) checks the error; no argument matches any', () {
      final err = AsyncError<int>(StateError('boom'), StackTrace.empty);
      expect(err, isNot(isAsyncError(null)));
      expect(err, isAsyncError());
      expect(err, isAsyncError(isA<StateError>()));
    });

    test('description shows the null check', () {
      expect(
        StringDescription().addDescriptionOf(isAsyncData(null)).toString(),
        'AsyncData with <null>',
      );
      expect(
        StringDescription().addDescriptionOf(isAsyncData()).toString(),
        'AsyncData',
      );
    });
  });
}
