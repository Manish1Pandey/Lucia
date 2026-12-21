import 'dart:math' as math;

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'frame.dart';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Done per day, the status split and focus time.
class InsightsScreen extends StatelessWidget {
  const InsightsScreen(this.app, {super.key});

  final App app;

  @override
  Widget build(BuildContext context) {
    final insights = app.insights;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TabHeader(
          app: app,
          title: 'Insights',
          trailing: IconButton(
            key: const Key('insights-refresh'),
            tooltip: 'Refresh',
            onPressed: insights.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ),
        Expanded(
          child: ContentWidth(
            child: Watch((_) {
              final state = insights.state;
              final stats = state.data;
              if (stats == null) {
                if (state case AsyncError(:final error)) {
                  return Problem(describe(error), onRetry: insights.refresh);
                }
                return const Center(child: CircularProgressIndicator());
              }
              final done = stats.donePerDay.fold(0, (a, d) => a + d.count);
              return RefreshIndicator(
                onRefresh: insights.refresh,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    Entrance(
                      child: Row(
                        children: [
                          Expanded(
                            child: _Number(
                              key: const Key('stat-done'),
                              label: 'Done this week',
                              value: done,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _Number(
                              label: 'Focus this week',
                              value: stats.focusWeek,
                              suffix: ' min',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Entrance(
                      index: 1,
                      child: Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Finished per day',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              height: 160,
                              child: _Bars(stats.donePerDay),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Entrance(
                      index: 2,
                      child: Panel(
                        child: Row(
                          children: [
                            SizedBox.square(
                              dimension: 132,
                              child: _Donut(stats),
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Where tasks are',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 10),
                                  for (final s in Status.values)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 4,
                                      ),
                                      child: Row(
                                        children: [
                                          StatusDot(s.index),
                                          const SizedBox(width: 8),
                                          Expanded(child: Text(s.label)),
                                          CountUp(
                                            stats.split[s] ?? 0,
                                            key: Key('split-${s.name}'),
                                            style: const TextStyle(
                                              fontFamily: mono,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _Number extends StatelessWidget {
  const _Number({
    required this.label,
    required this.value,
    this.suffix = '',
    super.key,
  });

  final String label;
  final int value;
  final String suffix;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
        CountUp(
          value,
          suffix: suffix,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ],
    ),
  );
}

/// Seven bars that grow from the bottom, one after another.
class _Bars extends StatelessWidget {
  const _Bars(this.days);

  final List<({DateTime day, int count})> days;

  @override
  Widget build(BuildContext context) {
    final top = math.max(1, days.fold(0, (a, d) => math.max(a, d.count)));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, d) in days.indexed)
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  '${d.count}',
                  style: const TextStyle(
                    fontFamily: mono,
                    fontSize: 11,
                    color: Palette.muted,
                  ),
                ),
                const SizedBox(height: 4),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: d.count / top),
                  duration: Duration(milliseconds: 500 + 70 * i),
                  curve: Curves.easeOutBack,
                  builder: (context, v, _) => Container(
                    // Room for the bounce: 100 * 1.1 + labels fits the 160 box.
                    height: 100 * v.clamp(0, 1.1) + 3,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Palette.violet, Palette.teal],
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _days[d.day.weekday - 1],
                  style: const TextStyle(fontSize: 11, color: Palette.muted),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Donut extends StatelessWidget {
  const _Donut(this.stats);

  final Stats stats;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 900),
    curve: Curves.easeOutCubic,
    builder: (context, t, _) => CustomPaint(
      painter: _DonutPainter([
        for (final s in Status.values) (stats.split[s] ?? 0).toDouble(),
      ], t),
      child: Center(
        child: CountUp(
          stats.total,
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
    ),
  );
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.values, this.t);

  final List<double> values;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 16.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final total = values.fold(0.0, (a, b) => a + b);
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = Palette.line,
    );
    if (total == 0) return;
    var start = -math.pi / 2;
    for (final (i, v) in values.indexed) {
      final sweep = 2 * math.pi * (v / total) * t;
      if (sweep > 0) {
        canvas.drawArc(
          rect,
          start,
          math.max(0, sweep - 0.04),
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.butt
            ..color = Palette.status(i),
        );
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => old.t != t || old.values != values;
}
