import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:getx_todo/todo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    // GetStorage always asks path_provider for a folder, which tests lack.
    final dir = Directory.systemTemp.createTempSync().path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir);
    await GetStorage.init();
    await GetStorage().erase();
  });
  tearDown(Get.reset);

  test('add, toggle, filter, delete and persisted counter', () async {
    final c = Get.put(TodoController(syncer: () async {}));
    c
      ..add('a')
      ..add('b')
      ..toggle(1);
    expect(c.doneCount.value, 1);
    c.filter.value = Filter.active;
    expect(c.visible.map((t) => t.title), ['a']);
    c.filter.value = Filter.done;
    expect(c.visible.map((t) => t.title), ['b']);
    c.delete(1);
    expect(c.todos.length, 1);

    Get.reset();
    final restarted = Get.put(TodoController(syncer: () async {}));
    expect(restarted.doneCount.value, 1);
  });

  test('sync goes loading -> error -> success on retry', () async {
    var calls = 0;
    final c = Get.put(TodoController(syncer: () async {
      if (++calls == 1) throw Exception('offline');
    }));
    await c.sync();
    expect(c.status.isError, isTrue);
    await c.sync();
    expect(c.status.isSuccess, isTrue);
  });
}
