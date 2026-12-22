import 'package:shared_preferences/shared_preferences.dart';
import 'package:signals/signals_flutter.dart';

enum Filter { all, active, done }

typedef Todo = ({int id, String title, bool done});

/// "Custom Shared Preferences Store (Flutter)" from the signals
/// PersistedSignal docs.
class SharedPreferencesStore implements SignalsKeyValueStore {
  final SharedPreferences prefs;
  SharedPreferencesStore(this.prefs);

  @override
  Future<String?> getItem(String key) async {
    return prefs.getString(key);
  }

  @override
  Future<void> setItem(String key, String value) async {
    await prefs.setString(key, value);
  }

  @override
  Future<void> removeItem(String key) async {
    await prefs.remove(key);
  }
}

class TodoStore {
  TodoStore({required this.syncer});

  final Future<void> Function() syncer;

  /// Lifetime count of items marked done, saved across restarts.
  final doneCount = PersistedIntSignal(0, 'doneCount');
  final todos = listSignal<Todo>([]);
  final filter = signal(Filter.all);
  final synced = asyncSignal<bool>(AsyncState.data(false));
  var _nextId = 0;

  late final visible = computed(
    () => switch (filter.value) {
      Filter.all => todos.toList(),
      Filter.active => todos.where((t) => !t.done).toList(),
      Filter.done => todos.where((t) => t.done).toList(),
    },
  );

  void add(String title) {
    if (title.trim().isEmpty) return;
    todos.add((id: _nextId++, title: title.trim(), done: false));
  }

  void toggle(int id) {
    final i = todos.indexWhere((t) => t.id == id);
    final t = todos[i];
    todos[i] = (id: t.id, title: t.title, done: !t.done);
    if (!t.done) {
      doneCount.value++;
    } else if (doneCount.value > 0) {
      doneCount.value--;
    }
  }

  void delete(int id) => todos.removeWhere((t) => t.id == id);

  Future<void> sync() async {
    try {
      synced.setLoading();
      await syncer();
      synced.setValue(true);
    } catch (err, stack) {
      synced.setError(err, stack);
    }
  }
}
