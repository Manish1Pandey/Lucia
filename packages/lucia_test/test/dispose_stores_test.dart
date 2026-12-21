import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_test/lucia_test.dart';

import 'support.dart';

class LoggedStore extends Store<int> {
  LoggedStore(this.log, this.name) : super(0);
  final List<String> log;
  final String name;

  @override
  void dispose() {
    log.add(name);
    super.dispose();
  }
}

class ThrowingStore extends Store<int> {
  ThrowingStore() : super(0);

  @override
  void dispose() {
    super.dispose();
    throw StateError('dispose failed');
  }
}

/// A plain service held by a StoreRef: not a store, still Disposable.
class Service implements Disposable {
  bool disposed = false;
  @override
  void dispose() => disposed = true;
}

final counterRef = StoreRef(CounterStore.new);
final sharedRef = StoreRef(CounterStore.new);
final serviceRef = StoreRef(Service.new);
final counterFamily = StoreRef.family<int, CounterStore>(CounterStore.new);

// Made by main, before any test: never tracked.
final fromMain = CounterStore();

void main() {
  group('disposeStoresAfterEachTest', () {
    disposeStoresAfterEachTest();

    late CounterStore fromSetUpAll;
    late CounterStore sharedInstance;
    late CounterStore fromSetUp;
    setUpAll(() {
      fromSetUpAll = CounterStore();
      sharedInstance = sharedRef.instance;
    });
    setUp(() => fromSetUp = CounterStore());

    late CounterStore leaked;
    late CounterStore disposedByTest;
    late CounterStore refInstance;
    late CounterStore familyMember;
    late Service service;
    late AsyncCell<int> pendingLoad;
    late ListCell<int> listCell;

    test('a test leaves stores, refs and family members undisposed', () {
      leaked = CounterStore()..increment();
      disposedByTest = CounterStore()..dispose();
      refInstance = counterRef.instance..increment();
      familyMember = counterFamily(7).read();
      service = serviceRef.instance;
      listCell = ListCell<int>()..add(1);
      pendingLoad = AsyncCell<int>.data(0)
        ..loadDebounced(const Duration(milliseconds: 300), () async => 1);
      expect(leaked.isDisposed, isFalse);
      expect(sharedRef.instance, same(sharedInstance));
    });

    test('they are disposed after it, each once', () {
      expect(leaked.isDisposed, isTrue);
      expect(leaked.disposed, 1);
      expect(disposedByTest.disposed, 1);
      expect(listCell.isDisposed, isTrue);
      expect(pendingLoad.isDisposed, isTrue);
    });

    test('stores made in setUp are covered too', () {
      // The previous test's setUp store is gone; this test's is live.
      expect(fromSetUp.isDisposed, isFalse);
    });

    test('StoreRef caches made in a test are cleared, as resetAll does', () {
      expect(refInstance.isDisposed, isTrue);
      expect(counterRef.hasInstance, isFalse);
      expect(counterRef.instance, isNot(same(refInstance)));
      expect(counterRef.instance.state, 0);
      expect(familyMember.isDisposed, isTrue);
      expect(counterFamily.keys, isEmpty);
      expect(service.disposed, isTrue);
      expect(serviceRef.hasInstance, isFalse);
    });

    test('stores and ref instances that existed before the test stay', () {
      expect(fromMain.isDisposed, isFalse);
      expect(fromSetUpAll.isDisposed, isFalse);
      expect(sharedInstance.isDisposed, isFalse);
      expect(sharedRef.instance, same(sharedInstance));
    });

    testWidgets('stores a Scope made are disposed once, by the Scope', (
      tester,
    ) async {
      late CounterStore scoped;
      await tester.pumpWidget(
        Scope(
          create: [CounterStore.new],
          child: Builder(
            builder: (context) {
              scoped = context.of<CounterStore>();
              return const SizedBox();
            },
          ),
        ),
      );
      leaked = scoped;
      expect(scoped.isDisposed, isFalse);
    });

    test('the Scope store was disposed exactly once', () {
      expect(leaked.isDisposed, isTrue);
      expect(leaked.disposed, 1);
    });

    tearDownAll(() {
      fromSetUpAll.dispose();
      sharedRef.reset();
    });
  });

  group('StoreTracker', () {
    test('disposes newest first, skips stores made before start', () {
      final log = <String>[];
      final before = LoggedStore(log, 'before');
      final tracker = StoreTracker.start();
      LoggedStore(log, 'a');
      final b = LoggedStore(log, 'b');
      LoggedStore(log, 'c');
      b.dispose();
      expect(tracker.liveStores.length, 2);
      tracker.stop();
      expect(log, ['b', 'c', 'a']);
      expect(before.isDisposed, isFalse);
      before.dispose();
    });

    test('every disposal runs when one throws; the first error is thrown', () {
      final tracker = StoreTracker.start();
      final first = CounterStore();
      ThrowingStore();
      final last = CounterStore();
      final ref = counterRef.instance;
      expect(tracker.stop, throwsA(isA<StateError>()));
      expect(first.isDisposed, isTrue);
      expect(last.isDisposed, isTrue);
      expect(ref.isDisposed, isTrue);
      expect(counterRef.hasInstance, isFalse);
    });

    test('stop twice does nothing; stores made after stop are not tracked', () {
      final tracker = StoreTracker.start();
      final a = CounterStore();
      tracker.stop();
      final after = CounterStore();
      tracker.stop();
      expect(a.disposed, 1);
      expect(after.isDisposed, isFalse);
      after.dispose();
    });
  });
}
