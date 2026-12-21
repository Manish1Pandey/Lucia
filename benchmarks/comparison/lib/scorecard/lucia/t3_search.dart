import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

import '../api.dart';

class Search extends AsyncStore<List<String>> {
  Search(this.api) {
    set(const AsyncData([]));
  }
  final Api api;

  void type(String q) => debounced(
    type,
    const Duration(milliseconds: 300),
    () => load(() => api.search(q)),
  );
}

Widget searchView(Api api, Widget Function(void Function(String)) field) =>
    Scope.watch(
      () => Search(api),
      (s) => Column(
        children: [field(s.type), Text(s.state.data?.join(', ') ?? '')],
      ),
    );
