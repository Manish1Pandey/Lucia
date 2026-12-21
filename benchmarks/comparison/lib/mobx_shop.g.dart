// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'mobx_shop.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$SearchStore on _SearchStore, Store {
  late final _$queryAtom = Atom(name: '_SearchStore.query', context: context);

  @override
  String get query {
    _$queryAtom.reportRead();
    return super.query;
  }

  @override
  set query(String value) {
    _$queryAtom.reportWrite(value, super.query, () {
      super.query = value;
    });
  }

  late final _$resultsAtom = Atom(
    name: '_SearchStore.results',
    context: context,
  );

  @override
  ObservableFuture<List<Product>> get results {
    _$resultsAtom.reportRead();
    return super.results;
  }

  @override
  set results(ObservableFuture<List<Product>> value) {
    _$resultsAtom.reportWrite(value, super.results, () {
      super.results = value;
    });
  }

  late final _$_SearchStoreActionController = ActionController(
    name: '_SearchStore',
    context: context,
  );

  @override
  void search(String value) {
    final _$actionInfo = _$_SearchStoreActionController.startAction(
      name: '_SearchStore.search',
    );
    try {
      return super.search(value);
    } finally {
      _$_SearchStoreActionController.endAction(_$actionInfo);
    }
  }

  @override
  void retry() {
    final _$actionInfo = _$_SearchStoreActionController.startAction(
      name: '_SearchStore.retry',
    );
    try {
      return super.retry();
    } finally {
      _$_SearchStoreActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''
query: ${query},
results: ${results}
    ''';
  }
}

mixin _$CartStore on _CartStore, Store {
  Computed<int>? _$totalComputed;

  @override
  int get total => (_$totalComputed ??= Computed<int>(
    () => super.total,
    name: '_CartStore.total',
  )).value;

  late final _$_CartStoreActionController = ActionController(
    name: '_CartStore',
    context: context,
  );

  @override
  void add(Product product) {
    final _$actionInfo = _$_CartStoreActionController.startAction(
      name: '_CartStore.add',
    );
    try {
      return super.add(product);
    } finally {
      _$_CartStoreActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''
total: ${total}
    ''';
  }
}
