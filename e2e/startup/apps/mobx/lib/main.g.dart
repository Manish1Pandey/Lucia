// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'main.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$CounterStore on _CounterStore, Store {
  late final _$countAtom = Atom(name: '_CounterStore.count', context: context);

  @override
  int get count {
    _$countAtom.reportRead();
    return super.count;
  }

  @override
  set count(int value) {
    _$countAtom.reportWrite(value, super.count, () {
      super.count = value;
    });
  }

  late final _$_CounterStoreActionController = ActionController(
    name: '_CounterStore',
    context: context,
  );

  @override
  void increment() {
    final _$actionInfo = _$_CounterStoreActionController.startAction(
      name: '_CounterStore.increment',
    );
    try {
      return super.increment();
    } finally {
      _$_CounterStoreActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''
count: ${count}
    ''';
  }
}

mixin _$TodoStore on _TodoStore, Store {
  late final _$itemsAtom = Atom(name: '_TodoStore.items', context: context);

  @override
  List<Todo> get items {
    _$itemsAtom.reportRead();
    return super.items;
  }

  @override
  set items(List<Todo> value) {
    _$itemsAtom.reportWrite(value, super.items, () {
      super.items = value;
    });
  }

  late final _$_TodoStoreActionController = ActionController(
    name: '_TodoStore',
    context: context,
  );

  @override
  void add(String t) {
    final _$actionInfo = _$_TodoStoreActionController.startAction(
      name: '_TodoStore.add',
    );
    try {
      return super.add(t);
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
  String toString() {
    return '''
items: ${items}
    ''';
  }
}
