// Regression: StoreTracker must not dispose the stores that a store made
// before the test own()s lazily during it (`late final x = own(...)`,
// `late final input = textCell()`), nor those children's inner cells.
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart'
    show StoreTracker, disposeStoresAfterEachTest;
import 'package:flutter_test/flutter_test.dart';

class SearchStore extends Store<String> {
  SearchStore() : super('');
  late final results = own(AsyncCell<List<String>>.data(const []));
  late final input = textCell(validate: (t) => t.isEmpty ? 'required' : null);
  late final group = own(FormCells([input]));
}

late SearchStore search;

void main() {
  setUpAll(() => search = SearchStore());

  disposeStoresAfterEachTest();

  test('first test touches the lazy fields', () {
    expect(search.results.state, isA<AsyncData<List<String>>>());
    search.input.set('a');
    search.input.set('');
    expect(search.input.error.state, 'required');
    expect(search.group.isDirty.state, isFalse);
  });

  test('lazy fields still work in a later test', () {
    expect(search.results.isDisposed, isFalse);
    expect(search.input.isDisposed, isFalse);
    expect(search.input.error.isDisposed, isFalse);
    expect(search.group.isDirty.isDisposed, isFalse);
    search.input.set('b');
    expect(search.input.error.state, isNull);
    expect(search.group.isDirty.state, isTrue);
  });

  test('lazy fields of a store made in the test are still disposed', () {
    final tracker = StoreTracker.start();
    final local = SearchStore();
    final results = local.results;
    final input = local.input;
    final error = input.error;
    tracker.stop();
    expect(local.isDisposed, isTrue);
    expect(results.isDisposed, isTrue);
    expect(input.isDisposed, isTrue);
    expect(error.isDisposed, isTrue);
  });
}
