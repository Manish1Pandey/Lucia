// AsyncCell.listenTo: a listener told of the loading state that starts a
// load, another listenTo or disposes the cell must not leave the stream
// subscription open.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  test('listener starting a load on AsyncLoading: stream closed on dispose',
      () async {
    final controller = StreamController<int>.broadcast();
    final cell = AsyncCell<int>.data(0);
    var once = false;
    cell.addListener(() {
      if (cell.peek is AsyncLoading && !once) {
        once = true;
        cell.load(() async => 5);
      }
    });
    cell.listenTo(controller.stream);
    await pumpEventQueue();
    cell.dispose();
    await pumpEventQueue();
    expect(controller.hasListener, isFalse);
    await controller.close();
  });

  test('listener calling listenTo(other) on AsyncLoading: first stream closed',
      () async {
    final first = StreamController<int>.broadcast();
    final second = StreamController<int>.broadcast();
    final cell = AsyncCell<int>.data(0);
    var once = false;
    cell.addListener(() {
      if (cell.peek is AsyncLoading && !once) {
        once = true;
        cell.listenTo(second.stream);
      }
    });
    cell.listenTo(first.stream);
    await pumpEventQueue();
    expect(first.hasListener, isFalse);
    expect(second.hasListener, isTrue);
    second.add(7);
    await pumpEventQueue();
    expect(cell.peek, isA<AsyncData<int>>());
    expect(cell.peek.data, 7);
    cell.dispose();
    await pumpEventQueue();
    expect(second.hasListener, isFalse);
    await first.close();
    await second.close();
  });

  test('listener disposing the cell on AsyncLoading: stream never kept open',
      () async {
    final controller = StreamController<int>.broadcast();
    final cell = AsyncCell<int>.data(0);
    cell.addListener(() {
      if (cell.peek is AsyncLoading) cell.dispose();
    });
    cell.listenTo(controller.stream);
    await pumpEventQueue();
    expect(controller.hasListener, isFalse);
    await controller.close();
  });

  test("stream's onListen starting a load: subscription cancelled", () async {
    final cell = AsyncCell<int>.data(0);
    final controller = StreamController<int>.broadcast(
      onListen: () => cell.load(() async => 5),
    );
    cell.listenTo(controller.stream);
    await pumpEventQueue();
    expect(controller.hasListener, isFalse);
    expect(cell.peek, isA<AsyncData<int>>());
    expect(cell.peek.data, 5);
    cell.dispose();
    await controller.close();
  });
}
