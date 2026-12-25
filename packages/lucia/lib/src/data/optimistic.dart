// Optimistic changes with rollback for `Mutation` (TanStack's `onMutate`
// + rollback, Riverpod's mutation docs). Its own library: unused, it costs
// nothing.
import 'dart:async';

import '../core.dart';

/// Optimistic runs of a [Mutation]: show the change first, undo it when
/// the server call fails.
extension MutationOptimistic<T> on Mutation<T> {
  /// Calls [apply] (change the screen now), then runs [action] like
  /// [Mutation.run]. When [action] fails, [rollback] puts things back
  /// before the mutation turns into [AsyncError] (the error is reported,
  /// not rethrown, as with [Mutation.run]). Both [apply] and [rollback]
  /// run in a batch, so readers see one change each. Like [Mutation.run],
  /// a call made while a run is in progress is dropped (it gets the running
  /// call's future), and then neither [apply] nor [rollback] runs.
  ///
  /// ```dart
  /// final like = Mutation<void>();
  /// like.runOptimistic(
  ///   () => api.like(postId),
  ///   apply: () => likes.update((n) => n + 1),
  ///   rollback: () => likes.update((n) => n - 1),
  /// );
  /// ```
  Future<void> runOptimistic(
    FutureOr<T> Function() action, {
    required void Function() apply,
    required void Function() rollback,
  }) => run(() async {
    batch(apply);
    try {
      return await action();
    } catch (_) {
      // Outside the mutation's run: disposing the mutation while [action]
      // ran cancels that run, and the state [apply] changed must still be
      // put back.
      luciaOutsideRun(() => batch(rollback));
      rethrow;
    }
  });
}
