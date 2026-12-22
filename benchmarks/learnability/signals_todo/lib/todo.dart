import 'package:shared_preferences/shared_preferences.dart';
import 'package:signals_flutter/signals_flutter.dart';

enum Filter { all, active, done }

typedef Todo = ({int id, String title, bool done});

/// signals' persisted signals save through a key-value store; this one is
/// shared_preferences (signals ships only an in-memory store).
class PrefsStore implements SignalsKeyValueStore {
  final _prefs = SharedPreferencesAsync();
  @override
  Future<String?> getItem(String key) => _prefs.getString(key);
  @override
  Future<void> setItem(String key, String value) =>
      _prefs.setString(key, value);
  @override
  Future<void> removeItem(String key) => _prefs.remove(key);
}

class TodoStore {
  TodoStore({required this.syncer, SignalsKeyValueStore? storage})
    : doneCount = PersistedIntSignal(0, 'doneCount', store: storage);

  final Future<void> Function() syncer;
  final PersistedIntSignal doneCount;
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
    synced.setLoading();
    try {
      await syncer();
      synced.setValue(true);
    } catch (e) {
      synced.setError(e);
    }
  }
}
