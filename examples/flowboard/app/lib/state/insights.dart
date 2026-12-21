import 'package:flutter_lucia/flutter_lucia.dart';

import '../data/api.dart';
import '../data/models.dart';

/// Done per day, status split and focus minutes.
final class Insights extends AsyncStore<Stats> {
  Insights(this.api);

  final Api api;

  Future<void> refresh() => load(api.stats);

  /// Forgets everything (sign-out).
  void clear() => set(const AsyncLoading());
}
