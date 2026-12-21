import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'ui.dart';

class CounterController extends GetxController {
  final count = 0.obs;
  void increment() => count.value++;
}

class TodoController extends GetxController {
  final items = <Todo>[].obs;
  void add(String t) => items.add(Todo(items.length, t, false));
  void toggle(int id) => items.value = [for (final t in items) t.id == id ? t.toggled() : t];
}

void main() {
  final c = Get.put(CounterController());
  final t = Get.put(TodoController());
  runApp(page(
    Obx(() => CounterView(c.count.value, c.increment)),
    Obx(() => TodoView(todos: t.items.toList(), onAdd: t.add, onToggle: t.toggle)),
  ));
}
