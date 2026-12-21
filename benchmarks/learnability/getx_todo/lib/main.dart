import 'dart:math';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'todo.dart';

Future<void> main() async {
  await GetStorage.init();
  runApp(const TodoApp());
}

final _random = Random();

Future<void> fakeSync() async {
  await Future<void>.delayed(const Duration(seconds: 1));
  if (_random.nextBool()) throw Exception('network down');
}

class TodoApp extends StatelessWidget {
  const TodoApp({super.key, this.syncer = fakeSync});

  final Future<void> Function() syncer;

  @override
  Widget build(BuildContext context) {
    Get.put(TodoController(syncer: syncer));
    // GetMaterialApp builds the old package:flutter/material MaterialApp, whose
    // localizations material_ui widgets do not see; no Get routes are used here.
    return const MaterialApp(home: TodoPage());
  }
}

class TodoPage extends GetView<TodoController> {
  const TodoPage({super.key});

  @override
  Widget build(BuildContext context) {
    final input = TextEditingController();
    void submit() {
      controller.add(input.text);
      input.clear();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Todos'),
        actions: [
          Obx(() => Padding(
                padding: const EdgeInsets.all(16),
                child: Badge(
                  key: const Key('doneBadge'),
                  label: Text('${controller.doneCount.value}'),
                  child: const Icon(Icons.check_circle),
                ),
              )),
        ],
      ),
      body: Column(children: [
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('input'),
              controller: input,
              onSubmitted: (_) => submit(),
            ),
          ),
          IconButton(key: const Key('add'), icon: const Icon(Icons.add), onPressed: submit),
        ]),
        Obx(() => SegmentedButton<Filter>(
              segments: [
                for (final f in Filter.values) ButtonSegment(value: f, label: Text(f.name)),
              ],
              selected: {controller.filter.value},
              onSelectionChanged: (s) => controller.filter.value = s.first,
            )),
        Obx(() => !controller.syncStarted.value
            ? TextButton(key: const Key('sync'), onPressed: controller.sync, child: const Text('Sync'))
            : controller.obx(
                (_) => TextButton(
                  key: const Key('sync'),
                  onPressed: controller.sync,
                  child: const Text('Synced - sync again'),
                ),
                onLoading: const CircularProgressIndicator(),
                onError: (error) => TextButton(
                  key: const Key('retry'),
                  onPressed: controller.sync,
                  child: Text('Failed: $error - Retry'),
                ),
              )),
        Expanded(
          child: Obx(() => ListView(children: [
                for (final t in controller.visible)
                  ListTile(
                    key: Key('todo-${t.id}'),
                    leading: Checkbox(value: t.done, onChanged: (_) => controller.toggle(t.id)),
                    title: Text(t.title),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () => controller.delete(t.id),
                    ),
                  ),
              ])),
        ),
      ]),
    );
  }
}
