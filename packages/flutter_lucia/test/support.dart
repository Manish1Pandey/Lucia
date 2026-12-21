import 'dart:async';

import 'package:flutter_lucia/flutter_lucia.dart';

/// Records everything the global observer receives.
class RecordingObserver extends LuciaObserver {
  final List<Transition<Object?>> transitions = [];
  final List<(String method, Object error)> errors = [];

  @override
  void onTransition(Transition<Object?> transition) =>
      transitions.add(transition);

  @override
  void onError(
    Readable<Object?> store,
    String method,
    Object error,
    StackTrace st,
  ) => errors.add((method, error));

  List<String> get methods => [for (final t in transitions) t.method];
}

/// Lets pending microtasks and zero-delay timers run.
Future<void> flush() => Future<void>.delayed(Duration.zero);

class CounterStore extends Store<int> {
  CounterStore([super.initial = 0]);
  int disposed = 0;

  void increment() => set(state + 1);
  void addTwo() => update((s) => s + 2);
  void reset() => set(0);
  void failingUpdate() => update((_) => throw StateError('boom'));

  Future<void> incrementLater() async {
    await flush();
    set(state + 1);
  }

  @override
  void dispose() {
    disposed++;
    super.dispose();
  }
}

class Profile {
  const Profile(this.name, this.age);
  final String name;
  final int age;

  @override
  bool operator ==(Object other) =>
      other is Profile && other.name == name && other.age == age;

  @override
  int get hashCode => Object.hash(name, age);
}

class ProfileStore extends Store<Profile> {
  ProfileStore() : super(const Profile('Ana', 30));
  void rename(String name) => set(Profile(name, state.age));
  void birthday() => set(Profile(state.name, state.age + 1));
}

/// Results are handed out by the test through [pending].
class SearchStore extends Store<List<String>> {
  SearchStore() : super(const []);
  int started = 0;
  final List<Completer<String>> pending = [];

  Future<String> _fetch() {
    started++;
    final completer = Completer<String>();
    pending.add(completer);
    return completer.future;
  }

  Future<void> dropSearch() => droppable(dropSearch, () async {
    final result = await _fetch();
    set([...state, result]);
  });

  Future<void> latestSearch() => restartable(latestSearch, () async {
    final result = await _fetch();
    set([result]);
  });

  Future<void> queuedSearch() => sequential(queuedSearch, () async {
    final result = await _fetch();
    set([...state, result]);
  });

  Future<void> failingTask() => droppable(failingTask, () async {
    await flush();
    throw StateError('task failed');
  });
}

class UserStore extends AsyncStore<String> {
  UserStore();
  UserStore.seeded(super.value) : super.data();

  Completer<String>? next;

  Future<String> _fetch() {
    next = Completer<String>();
    return next!.future;
  }

  Future<void> refresh() => load(_fetch);
}
