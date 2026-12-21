import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

enum Filter { all, active, done }

class Todo {
  Todo(this.id, this.title, {this.done = false});
  final int id;
  final String title;
  bool done;
}

class TodoController extends GetxController with StateMixin<void> {
  TodoController({required this.syncer, GetStorage? box}) : box = box ?? GetStorage();

  final Future<void> Function() syncer;
  final GetStorage box;

  final todos = <Todo>[].obs;
  final filter = Filter.all.obs;
  final doneCount = 0.obs;
  final syncStarted = false.obs;
  var _nextId = 0;

  @override
  void onInit() {
    super.onInit();
    doneCount.value = box.read<int>('doneCount') ?? 0;
    ever(doneCount, (int v) => box.write('doneCount', v));
  }

  List<Todo> get visible => switch (filter.value) {
        Filter.all => todos.toList(),
        Filter.active => todos.where((t) => !t.done).toList(),
        Filter.done => todos.where((t) => t.done).toList(),
      };

  void add(String title) {
    if (title.trim().isEmpty) return;
    todos.add(Todo(_nextId++, title.trim()));
  }

  void toggle(int id) {
    final todo = todos.firstWhere((t) => t.id == id);
    todo.done = !todo.done;
    todos.refresh();
    if (todo.done) {
      doneCount.value++;
    } else if (doneCount.value > 0) {
      doneCount.value--;
    }
  }

  void delete(int id) => todos.removeWhere((t) => t.id == id);

  Future<void> sync() async {
    syncStarted.value = true;
    change(null, status: RxStatus.loading());
    try {
      await syncer();
      change(null, status: RxStatus.success());
    } catch (e) {
      change(null, status: RxStatus.error('$e'));
    }
  }
}
