import 'dart:async';

import 'package:flutter_lucia/flutter_lucia.dart';

import '../data/api.dart';
import 'insights.dart';
import 'settings.dart';

typedef FocusData = ({
  Duration total,
  Duration left,
  bool running,
  int? taskId,
});

/// The focus timer. It keeps running while other tabs are shown.
final class FocusTimer extends Store<FocusData> {
  FocusTimer(
    this.api,
    this.settings,
    this.insights, {
    this.second = const Duration(seconds: 1),
  }) : super((
         total: _minutes(25),
         left: _minutes(25),
         running: false,
         taskId: null,
       )) {
    // While idle and untouched, follow the quick-focus setting.
    effect(() {
      final planned = this.planned;
      final s = peek;
      if (!s.running && s.left == s.total && s.total != planned) {
        set((total: planned, left: planned, running: false, taskId: s.taskId));
      }
    });
  }

  final Api api;
  final Settings settings;
  final Insights insights;

  /// How long one timer second really takes (shorter in tests).
  final Duration second;

  Timer? _timer;

  /// Finished sessions since start; the screen celebrates each one.
  final finished = 0.cell;
  final saving = Mutation<void>(event: 'focus_saved');

  Duration get planned => _minutes(settings.state.quickFocus ? 5 : 25);

  double get progress => state.total == Duration.zero
      ? 0
      : 1 - state.left.inMilliseconds / state.total.inMilliseconds;

  void choose(int? taskId) => set((
    total: state.total,
    left: state.left,
    running: state.running,
    taskId: taskId,
  ));

  void start() {
    if (state.running) return;
    final fresh = state.left == Duration.zero;
    final total = fresh ? planned : state.total;
    set((
      total: total,
      left: fresh ? total : state.left,
      running: true,
      taskId: state.taskId,
    ));
    _timer = Timer.periodic(second, (_) => _tick());
    track('focus_started', {'minutes': total.inMinutes});
  }

  void pause() {
    _timer?.cancel();
    set((
      total: state.total,
      left: state.left,
      running: false,
      taskId: state.taskId,
    ));
  }

  void reset() {
    _timer?.cancel();
    set((total: planned, left: planned, running: false, taskId: state.taskId));
  }

  void _tick() {
    final left = state.left - const Duration(seconds: 1);
    if (left > Duration.zero) {
      set((
        total: state.total,
        left: left,
        running: true,
        taskId: state.taskId,
      ));
      return;
    }
    _timer?.cancel();
    set((
      total: state.total,
      left: Duration.zero,
      running: false,
      taskId: state.taskId,
    ));
    _finish();
  }

  Future<void> _finish() async {
    finished.value++;
    final minutes = state.total.inMinutes;
    track('focus_done', {'minutes': minutes});
    await saving.run(() => api.focusDone(minutes, taskId: state.taskId));
    unawaited(insights.refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static Duration _minutes(int m) => Duration(minutes: m);
}
