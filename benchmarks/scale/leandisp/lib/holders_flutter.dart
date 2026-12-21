import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:get/get.dart';

import 'holders_pure.dart';

// ---- GetX ----
class GetxHolders extends Holders {
  late List<RxInt> _rx;
  late List<Worker> _workers;
  @override
  int get harnessLists => 2;
  @override
  void create(int count) {
    _rx = List.generate(count, (_) => 0.obs, growable: false);
    _workers = List.generate(
      count,
      (i) => ever<int>(_rx[i], tick1),
      growable: false,
    );
  }

  @override
  void set(int i, int v) => _rx[i].value = v;
  @override
  Future<void> dispose() async {
    for (var i = 0; i < _rx.length; i++) {
      _workers[i].dispose();
      _rx[i].close();
    }
  }
}

// ---- Provider / ChangeNotifier ----
class _ScaleModel extends ChangeNotifier {
  int value = 0;
  void set(int v) {
    value = v;
    notifyListeners();
  }
}

class ProviderHolders extends Holders {
  late List<_ScaleModel> _models;
  @override
  int get harnessLists => 1;
  @override
  void create(int count) {
    _models = List.generate(
      count,
      (_) => _ScaleModel()..addListener(tick0),
      growable: false,
    );
  }

  @override
  void set(int i, int v) => _models[i].set(v);
  @override
  Future<void> dispose() async {
    for (final m in _models) {
      m.dispose();
    }
  }
}


final flutterRow = <String, Holders Function()>{
  'GetX': GetxHolders.new,
  'Provider': ProviderHolders.new,
  // Lucia again, built with the same method, to tie the two methods together.
  'Lucia': LuciaHolders.new,
  'LuciaLean': LuciaLeanHolders.new,
};
