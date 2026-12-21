import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../data/models.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'frame.dart';
import 'task_screen.dart';

/// The focus timer: a ring that empties as the time runs down.
class FocusScreen extends StatelessWidget {
  const FocusScreen(this.app, {super.key});

  final App app;

  @override
  Widget build(BuildContext context) {
    final focus = app.focus;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TabHeader(app: app, title: 'Focus'),
        Expanded(
          child: ContentWidth(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                Watch((_) {
                  final s = focus.state;
                  final open = [
                    for (final t in app.board.tasks)
                      if (t.status != Status.done) t,
                  ];
                  final chosen = open.any((t) => t.id == s.taskId)
                      ? s.taskId
                      : null;
                  return DropdownButtonFormField<int?>(
                    key: const Key('focus-task'),
                    initialValue: chosen,
                    decoration: const InputDecoration(labelText: 'Working on'),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('No particular task'),
                      ),
                      for (final t in open)
                        DropdownMenuItem(
                          value: t.id,
                          child: Text(t.title, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: s.running ? null : focus.choose,
                  );
                }),
                const SizedBox(height: 28),
                Center(child: _Dial(app: app)),
                const SizedBox(height: 28),
                Watch((_) {
                  final s = focus.state;
                  final fresh = s.left == s.total;
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 200),
                        opacity: fresh && !s.running ? 0.35 : 1,
                        child: IconButton.outlined(
                          key: const Key('focus-reset'),
                          onPressed: fresh && !s.running ? null : focus.reset,
                          icon: const Icon(Icons.replay_rounded),
                        ),
                      ),
                      const SizedBox(width: 18),
                      SizedBox(
                        width: 170,
                        child: GradientButton(
                          key: const Key('focus-toggle'),
                          icon: s.running
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          label: s.running
                              ? 'Pause'
                              : (fresh || s.left == Duration.zero
                                    ? 'Start'
                                    : 'Resume'),
                          onPressed: s.running ? focus.pause : focus.start,
                        ),
                      ),
                    ],
                  );
                }),
                const SizedBox(height: 28),
                Watch((_) {
                  final stats = app.insights.state.data;
                  return Row(
                    children: [
                      Expanded(
                        child: _Figure(
                          label: 'Today',
                          minutes: stats?.focusToday ?? 0,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _Figure(
                          label: 'Last 7 days',
                          minutes: stats?.focusWeek ?? 0,
                        ),
                      ),
                    ],
                  );
                }),
                const SizedBox(height: 12),
                Watch(
                  (context) => Text(
                    'Sessions are ${app.settings.state.quickFocus ? 5 : 25} minutes. Change it in Profile.',
                    textAlign: TextAlign.center,
                    style: text.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Dial extends StatefulWidget {
  const _Dial({required this.app});

  final App app;

  @override
  State<_Dial> createState() => _DialState();
}

class _DialState extends State<_Dial> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    widget.app.focus.finished.addListener(_celebrate);
  }

  void _celebrate() => _pulse.forward(from: 0);

  @override
  void dispose() {
    widget.app.focus.finished.removeListener(_celebrate);
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Watch((_) {
    final focus = widget.app.focus;
    final s = focus.state;
    final m = s.left.inMinutes.toString().padLeft(2, '0');
    final sec = (s.left.inSeconds % 60).toString().padLeft(2, '0');
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final t = Curves.easeOut.transform(_pulse.value);
        return Stack(
          alignment: Alignment.center,
          children: [
            if (_pulse.isAnimating)
              Container(
                width: 260 + 80 * t,
                height: 260 + 80 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Palette.teal.withValues(alpha: 1 - t),
                    width: 3,
                  ),
                ),
              ),
            child!,
          ],
        );
      },
      child: SizedBox.square(
        dimension: 260,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: 1 - focus.progress),
          duration: const Duration(milliseconds: 900),
          curve: Curves.linear,
          builder: (context, v, _) => CustomPaint(
            painter: RingPainter(v, stroke: 14),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$m:$sec',
                    key: const Key('focus-time'),
                    style: const TextStyle(
                      fontFamily: mono,
                      fontSize: 52,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      s.running
                          ? 'Focusing'
                          : (s.left == Duration.zero
                                ? 'Done. Nice work.'
                                : 'Ready'),
                      key: ValueKey('${s.running}-${s.left == Duration.zero}'),
                      style: const TextStyle(color: Palette.muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  });
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.minutes});

  final String label;
  final int minutes;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
        CountUp(
          minutes,
          suffix: ' min',
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ],
    ),
  );
}
