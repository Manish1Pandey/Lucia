// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'todo.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$Todo on _Todo, Store {
  late final _$doneAtom = Atom(name: '_Todo.done', context: context);

  @override
  bool get done {
    _$doneAtom.reportRead();
    return super.done;
  }

  @override
  set done(bool value) {
    _$doneAtom.reportWrite(value, super.done, () {
      super.done = value;
    });
  }

  @override
  String toString() {
    return '''
done: ${done}
    ''';
  }
}

mixin _$TodoStore on _TodoStore, Store {
  Computed<List<Todo>>? _$visibleComputed;

  @override
  List<Todo> get visible => (_$visibleComputed ??= Computed<List<Todo>>(
    () => super.visible,
    name: '_TodoStore.visible',
  )).value;

  late final _$todosAtom = Atom(name: '_TodoStore.todos', context: context);

  @override
  ObservableList<Todo> get todos {
    _$todosAtom.reportRead();
    return super.todos;
  }

  @override
  set todos(ObservableList<Todo> value) {
    _$todosAtom.reportWrite(value, super.todos, () {
      super.todos = value;
    });
  }

  late final _$filterAtom = Atom(name: '_TodoStore.filter', context: context);

  @override
  Filter get filter {
    _$filterAtom.reportRead();
    return super.filter;
  }

  @override
  set filter(Filter value) {
    _$filterAtom.reportWrite(value, super.filter, () {
      super.filter = value;
    });
  }

  late final _$doneCountAtom = Atom(
    name: '_TodoStore.doneCount',
    context: context,
  );

  @override
  int get doneCount {
    _$doneCountAtom.reportRead();
    return super.doneCount;
  }

  @override
  set doneCount(int value) {
    _$doneCountAtom.reportWrite(value, super.doneCount, () {
      super.doneCount = value;
    });
  }

  late final _$syncStatusAtom = Atom(
    name: '_TodoStore.syncStatus',
    context: context,
  );

  @override
  SyncStatus get syncStatus {
    _$syncStatusAtom.reportRead();
    return super.syncStatus;
  }

  @override
  set syncStatus(SyncStatus value) {
    _$syncStatusAtom.reportWrite(value, super.syncStatus, () {
      super.syncStatus = value;
    });
  }

  late final _$syncErrorAtom = Atom(
    name: '_TodoStore.syncError',
    context: context,
  );

  @override
  Object? get syncError {
    _$syncErrorAtom.reportRead();
    return super.syncError;
  }

  @override
  set syncError(Object? value) {
    _$syncErrorAtom.reportWrite(value, super.syncError, () {
      super.syncError = value;
    });
  }

  late final _$loadDoneCountAsyncAction = AsyncAction(
    '_TodoStore.loadDoneCount',
    context: context,
  );

  @override
  Future<void> loadDoneCount() {
    return _$loadDoneCountAsyncAction.run(() => super.loadDoneCount());
  }

  late final _$syncAsyncAction = AsyncAction(
    '_TodoStore.sync',
    context: context,
  );

  @override
  Future<void> sync() {
    return _$syncAsyncAction.run(() => super.sync());
  }

  late final _$_TodoStoreActionController = ActionController(
    name: '_TodoStore',
    context: context,
  );

  @override
  void setFilter(Filter value) {
    final _$actionInfo = _$_TodoStoreActionController.startAction(
      name: '_TodoStore.setFilter',
    );
    try {
      return super.setFilter(value);
    } finally {
      _$_TodoStoreActionController.endAction(_$actionInfo);
    }
  }

  @override
  void add(String title) {
    final _$actionInfo = _$_TodoStoreActionController.startAction(
      name: '_TodoStore.add',
    );
    try {
      return super.add(title);
    } finally {
      _$_TodoStoreActionController.endAction(_$actionInfo);
    }
  }

  @override
  void toggle(int id) {
    final _$actionInfo = _$_TodoStoreActionController.startAction(
      name: '_TodoStore.toggle',
    );
    try {
      return super.toggle(id);
    } finally {
      _$_TodoStoreActionController.endAction(_$actionInfo);
    }
  }

  @override
  void delete(int id) {
    final _$actionInfo = _$_TodoStoreActionController.startAction(
      name: '_TodoStore.delete',
    );
    try {
      return super.delete(id);
    } finally {
      _$_TodoStoreActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''
todos: ${todos},
filter: ${filter},
doneCount: ${doneCount},
syncStatus: ${syncStatus},
syncError: ${syncError},
visible: ${visible}
    ''';
  }
}
