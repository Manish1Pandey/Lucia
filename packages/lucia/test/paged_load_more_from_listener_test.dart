// Regression test: PagedCell.loadMore() called from a listener at the
// moment the first page (or a refresh) lands must fetch the next page.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

Future<void> wait([int ms = 0]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  test('loadMore from a listener when the first page lands', () async {
    final fetched = <int>[];
    final feed = PagedCell<int, int>((page) async {
      fetched.add(page);
      return PageResult([page], next: page < 5 ? page + 1 : null);
    }, first: 1);
    var calls = 0;
    void listener() {
      if (calls == 0 && feed.peek is AsyncData) {
        calls++;
        feed.loadMore();
      }
    }

    feed.addListener(listener);
    await wait(20);
    expect(calls, 1);
    expect(fetched, [1, 2]);
    expect(feed.peek.data, [1, 2]);

    // Same after a refresh.
    fetched.clear();
    calls = 0;
    await feed.refresh();
    await wait(20);
    expect(calls, 1);
    expect(fetched, [1, 2]);
    expect(feed.peek.data, [1, 2]);
    feed.dispose();
  });
}
