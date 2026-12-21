import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// A slow-moving teal/violet glow behind every screen.
class Backdrop extends StatefulWidget {
  const Backdrop({required this.child, super.key});

  final Widget child;

  @override
  State<Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<Backdrop>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  )..repeat();

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: Palette.background),
      RepaintBoundary(
        child: AnimatedBuilder(
          animation: _motion,
          builder: (context, _) => CustomPaint(painter: _Glow(_motion.value)),
        ),
      ),
      widget.child,
    ],
  );
}

class _Glow extends CustomPainter {
  _Glow(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final a = t * 2 * math.pi;
    void blob(Color color, Offset centre, double radius) {
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: 0.16), color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: centre, radius: radius)),
      );
    }

    final r = size.shortestSide * 0.7;
    blob(
      Palette.teal,
      Offset(
        size.width * (0.2 + 0.08 * math.cos(a)),
        size.height * (0.12 + 0.05 * math.sin(a)),
      ),
      r,
    );
    blob(
      Palette.violet,
      Offset(
        size.width * (0.85 + 0.06 * math.sin(a)),
        size.height * (0.75 + 0.06 * math.cos(a)),
      ),
      r,
    );
  }

  @override
  bool shouldRepaint(_Glow old) => old.t != t;
}

/// A dark card with a hairline border.
class Panel extends StatelessWidget {
  const Panel({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.glow = false,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Draws an accent border (a drop target, a selected card).
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      padding: padding,
      decoration: BoxDecoration(
        color: Palette.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: glow ? primary : Palette.line,
          width: glow ? 1.5 : 1,
        ),
        boxShadow: [
          if (glow)
            BoxShadow(color: primary.withValues(alpha: 0.25), blurRadius: 24),
        ],
      ),
      // Ink from list tiles and buttons inside paints on this, not under the card.
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// Text painted with the accent gradient.
class GradientText extends StatelessWidget {
  const GradientText(this.text, {this.style, super.key});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => ShaderMask(
    shaderCallback: (rect) => Palette.gradient.createShader(rect),
    blendMode: BlendMode.srcIn,
    child: Text(text, style: style),
  );
}

/// The gradient call-to-action button.
class GradientButton extends StatelessWidget {
  const GradientButton({
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.icon,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Pressable(
      onTap: enabled ? onPressed : null,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: enabled ? 1 : 0.6,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            gradient: Palette.gradient,
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: busy
                ? const SizedBox.square(
                    key: ValueKey('busy'),
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Palette.background,
                    ),
                  )
                : Row(
                    key: const ValueKey('label'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 18, color: Palette.background),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        label,
                        style: const TextStyle(
                          fontFamily: heading,
                          fontWeight: FontWeight.w800,
                          color: Palette.background,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Shrinks a little while pressed.
class Pressable extends StatefulWidget {
  const Pressable({required this.child, this.onTap, super.key});

  final Widget child;
  final VoidCallback? onTap;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (widget.onTap != null && down != _down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTapDown: (_) => _set(true),
    onTapUp: (_) => _set(false),
    onTapCancel: () => _set(false),
    onTap: widget.onTap,
    child: AnimatedScale(
      scale: _down ? 0.96 : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

/// Fades and lifts [child] in, [index] steps after the first.
class Entrance extends StatefulWidget {
  const Entrance({required this.child, this.index = 0, super.key});

  final Widget child;
  final int index;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(
      Duration(milliseconds: 45 * math.min(widget.index, 10)),
      () {
        if (mounted) _c.forward();
      },
    );
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.12),
          end: Offset.zero,
        ).animate(curve),
        child: widget.child,
      ),
    );
  }
}

/// A number that counts up to [value].
class CountUp extends StatelessWidget {
  const CountUp(this.value, {this.style, this.suffix = '', super.key});

  final int value;
  final TextStyle? style;
  final String suffix;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: value.toDouble()),
    duration: const Duration(milliseconds: 900),
    curve: Curves.easeOutCubic,
    builder: (context, v, _) => Text('${v.round()}$suffix', style: style),
  );
}

/// A failure with a retry button.
class Problem extends StatelessWidget {
  const Problem(this.message, {this.onRetry, super.key});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, color: Palette.muted, size: 40),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ],
      ),
    ),
  );
}

/// The small status dot used across screens.
class StatusDot extends StatelessWidget {
  const StatusDot(this.index, {super.key});

  final int index;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(
      color: Palette.status(index),
      shape: BoxShape.circle,
    ),
  );
}

/// Keeps a screen's content at a readable width on wide windows.
class ContentWidth extends StatelessWidget {
  const ContentWidth({required this.child, this.maxWidth = 820, super.key});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}
