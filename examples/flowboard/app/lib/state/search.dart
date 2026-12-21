import 'package:flutter_lucia/flutter_lucia.dart';

import '../data/api.dart';
import '../data/models.dart';

/// Server search as you type: waits for a pause; the latest answer wins.
final class Search extends AsyncStore<List<Task>> {
  Search(this.api) {
    set(const AsyncData([]));
  }

  final Api api;
  final query = ''.cell;

  void type(String text) {
    query.value = text;
    debounced(type, const Duration(milliseconds: 300), () {
      final q = text.trim();
      if (q.isEmpty) {
        set(const AsyncData([]));
        return Future<void>.value();
      }
      track('search', {'length': q.length});
      return load(() => api.tasks(query: q));
    });
  }
}
