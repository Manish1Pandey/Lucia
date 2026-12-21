import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'theme.dart';

/// What every panel screen sits in: text direction, media query, default
/// text style, an overlay for hints, and the colors.
class LuciaFrame extends StatelessWidget {
  const LuciaFrame({super.key, required this.colors, required this.child});

  final LuciaColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget content = LuciaTheme(
      colors: colors,
      child: DefaultTextStyle(
        style: TextStyle(
          color: colors.onSurface,
          fontSize: LuciaText.body,
          height: 1.3,
        ),
        child: ColoredBox(
          color: colors.surface,
          child: Overlay(initialEntries: [OverlayEntry(builder: (_) => child)]),
        ),
      ),
    );
    if (Directionality.maybeOf(context) == null) {
      content = Directionality(textDirection: TextDirection.ltr, child: content);
    }
    if (MediaQuery.maybeOf(context) == null) {
      content = MediaQuery.fromView(view: View.of(context), child: content);
    }
    return content;
  }
}

/// A short label shown under [child] while the mouse rests on it.
class Hint extends StatefulWidget {
  const Hint({super.key, required this.message, required this.child});

  final String message;
  final Widget child;

  @override
  State<Hint> createState() => _HintState();
}

class _HintState extends State<Hint> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();

  void _show(bool visible) {
    if (visible == _portal.isShowing) return;
    visible ? _portal.show() : _portal.hide();
  }

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    return MouseRegion(
      onEnter: (_) => _show(true),
      onExit: (_) => _show(false),
      child: CompositedTransformTarget(
        link: _link,
        child: OverlayPortal(
          controller: _portal,
          overlayChildBuilder: (_) => Positioned(
            left: 0,
            top: 0,
            child: CompositedTransformFollower(
              link: _link,
              targetAnchor: Alignment.bottomCenter,
              followerAnchor: Alignment.topCenter,
              offset: const Offset(0, 4),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.onSurface.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      widget.message,
                      style: TextStyle(color: colors.surface, fontSize: LuciaText.small),
                    ),
                  ),
                ),
              ),
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Something clickable: hover color, hand cursor, Enter/Space, semantics.
class Clickable extends StatefulWidget {
  const Clickable({
    super.key,
    required this.onTap,
    required this.child,
    this.label,
    this.selected = false,
    this.borderRadius = BorderRadius.zero,
    this.color,
    this.hoverColor,
  });

  final VoidCallback? onTap;
  final Widget child;

  /// The accessibility label (and hint, see [IconButton]).
  final String? label;
  final bool selected;
  final BorderRadius borderRadius;
  final Color? color;
  final Color? hoverColor;

  @override
  State<Clickable> createState() => _ClickableState();
}

class _ClickableState extends State<Clickable> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    final enabled = widget.onTap != null;
    final base = widget.selected ? colors.selected : widget.color;
    final background = enabled && (_hover || _focus)
        ? Color.alphaBlend(widget.hoverColor ?? colors.hover, base ?? const Color(0x00000000))
        : base;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: widget.selected,
      label: widget.label,
      onTap: widget.onTap,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: background,
              borderRadius: widget.borderRadius,
              border: _focus ? Border.all(color: colors.primary) : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// A filled text button.
class FilledTextButton extends StatelessWidget {
  const FilledTextButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    return Clickable(
      onTap: onPressed,
      color: colors.primary,
      hoverColor: colors.onPrimary.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Text(
          label,
          style: TextStyle(
            color: colors.onPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// A square button showing a drawn glyph, with a [Hint].
class IconButton extends StatelessWidget {
  const IconButton({
    super.key,
    required this.hint,
    required this.glyph,
    required this.onPressed,
    this.color,
    this.background,
    this.size = 32,
  });

  final String hint;
  final Glyph glyph;
  final VoidCallback? onPressed;

  /// The glyph's color; [LuciaColors.onSurfaceVariant] when null.
  final Color? color;

  /// What the button sits on (fills [Glyph.copy]'s front sheet).
  final Color? background;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    return Hint(
      message: hint,
      child: Clickable(
        onTap: onPressed,
        label: hint,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _GlyphPainter(
              glyph,
              color ?? colors.onSurfaceVariant,
              background ?? colors.surface,
            ),
          ),
        ),
      ),
    );
  }
}

/// Glyphs drawn with paths, so the panel needs no icon font.
enum Glyph { refresh, close, search, copy }

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph, this.color, [this.background = const Color(0x00000000)]);

  final Glyph glyph;
  final Color color;

  /// What a filled part (the front sheet of [Glyph.copy]) is filled with.
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    switch (glyph) {
      case Glyph.refresh:
        final center = size.center(Offset.zero);
        const r = 6.5;
        final rect = Rect.fromCircle(center: center, radius: r);
        // A circle open at the top right, with an arrow head at its end.
        const start = -math.pi / 2 + 0.55;
        const sweep = 2 * math.pi - 0.9;
        canvas.drawArc(rect, start, sweep, false, paint);
        const end = start + sweep;
        final tip = center + Offset(math.cos(end), math.sin(end)) * r;
        final head = Path()
          ..moveTo(tip.dx + 3.6, tip.dy - 0.6)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(tip.dx + 0.9, tip.dy - 3.8);
        canvas.drawPath(head, paint);
      case Glyph.close:
        final c = size.center(Offset.zero);
        const d = 4.5;
        canvas
          ..drawLine(c + const Offset(-d, -d), c + const Offset(d, d), paint)
          ..drawLine(c + const Offset(d, -d), c + const Offset(-d, d), paint);
      case Glyph.search:
        final c = size.center(const Offset(-1.5, -1.5));
        canvas
          ..drawCircle(c, 4.5, paint)
          ..drawLine(c + const Offset(3.3, 3.3), c + const Offset(7, 7), paint);
      case Glyph.copy:
        final c = size.center(Offset.zero);
        final back = Rect.fromLTWH(c.dx - 5.5, c.dy - 5.5, 8, 9);
        final front = Rect.fromLTWH(c.dx - 2.5, c.dy - 2.5, 8, 9);
        canvas
          ..drawRRect(RRect.fromRectAndRadius(back, const Radius.circular(1.5)), paint)
          ..drawRRect(
            RRect.fromRectAndRadius(front, const Radius.circular(1.5)),
            Paint()..color = background,
          )
          ..drawRRect(RRect.fromRectAndRadius(front, const Radius.circular(1.5)), paint);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) =>
      oldDelegate.glyph != glyph ||
      oldDelegate.color != color ||
      oldDelegate.background != background;
}

/// An indeterminate progress line.
class ProgressLine extends StatefulWidget {
  const ProgressLine({super.key});

  @override
  State<ProgressLine> createState() => _ProgressLineState();
}

class _ProgressLineState extends State<ProgressLine>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    return Semantics(
      label: 'Loading',
      child: SizedBox(
        height: 3,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            painter: _ProgressPainter(
              _controller.value,
              colors.primary,
              colors.primary.withValues(alpha: 0.2),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgressPainter extends CustomPainter {
  const _ProgressPainter(this.t, this.color, this.track);

  final double t;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = track);
    final width = size.width * 0.3;
    final left = (size.width + width) * Curves.easeInOut.transform(t) - width;
    canvas.drawRect(
      Rect.fromLTWH(left, 0, width, size.height),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_ProgressPainter oldDelegate) => oldDelegate.t != t;
}

/// A one-pixel line: vertical in a [Row], horizontal in a [Column].
class Rule extends StatelessWidget {
  const Rule.vertical({super.key}) : vertical = true;
  const Rule.horizontal({super.key}) : vertical = false;

  final bool vertical;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: vertical ? 1 : null,
    height: vertical ? null : 1,
    child: ColoredBox(color: LuciaTheme.of(context).divider),
  );
}

/// Picks one of `0..max` by dragging, clicking or the arrow keys. Calls
/// [onChanged] once per step, not once per pixel.
class TimelineSlider extends StatefulWidget {
  const TimelineSlider({
    super.key,
    required this.value,
    required this.max,
    required this.onChanged,
    this.label,
  });

  /// The selected step, `0..max`.
  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  /// Shown above the thumb while dragging, for step `i`.
  final String Function(int i)? label;

  @override
  State<TimelineSlider> createState() => _TimelineSliderState();
}

class _TimelineSliderState extends State<TimelineSlider> {
  static const _thumb = 8.0;
  int? _dragging;
  bool _focus = false;

  int get _shown => _dragging ?? widget.value;

  int _stepAt(double dx, double width) {
    final track = width - 2 * _thumb;
    if (track <= 0 || widget.max <= 0) return 0;
    final t = ((dx - _thumb) / track).clamp(0.0, 1.0);
    return (t * widget.max).round();
  }

  void _select(int step) {
    final clamped = step.clamp(0, widget.max);
    if (clamped != _shown) widget.onChanged(clamped);
  }

  void _drag(double dx, double width) {
    final step = _stepAt(dx, width);
    if (step == _dragging) return;
    setState(() => _dragging = step);
    widget.onChanged(step);
  }

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    final label = _dragging != null ? widget.label?.call(_dragging!) : null;
    return Semantics(
      slider: true,
      value: widget.label?.call(_shown) ?? '$_shown',
      increasedValue: widget.label?.call(math.min(_shown + 1, widget.max)),
      decreasedValue: widget.label?.call(math.max(_shown - 1, 0)),
      onIncrease: () => _select(_shown + 1),
      onDecrease: () => _select(_shown - 1),
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowLeft): _StepIntent(-1),
          SingleActivator(LogicalKeyboardKey.arrowRight): _StepIntent(1),
          SingleActivator(LogicalKeyboardKey.home): _StepIntent(-1 << 30),
          SingleActivator(LogicalKeyboardKey.end): _StepIntent(1 << 30),
        },
        actions: {
          _StepIntent: CallbackAction<_StepIntent>(
            onInvoke: (intent) {
              _select(_shown + intent.delta);
              return null;
            },
          ),
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: (d) => _select(_stepAt(d.localPosition.dx, width)),
              onHorizontalDragStart: (d) => _drag(d.localPosition.dx, width),
              onHorizontalDragUpdate: (d) => _drag(d.localPosition.dx, width),
              onHorizontalDragEnd: (_) => setState(() => _dragging = null),
              onHorizontalDragCancel: () => setState(() => _dragging = null),
              child: SizedBox(
                height: 40,
                child: CustomPaint(
                  painter: _SliderPainter(
                    value: _shown,
                    max: widget.max,
                    thumb: _thumb,
                    active: colors.primary,
                    inactive: colors.primary.withValues(alpha: 0.24),
                    focus: _focus,
                    label: label,
                    labelColor: colors.onPrimary,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _StepIntent extends Intent {
  const _StepIntent(this.delta);
  final int delta;
}

class _SliderPainter extends CustomPainter {
  _SliderPainter({
    required this.value,
    required this.max,
    required this.thumb,
    required this.active,
    required this.inactive,
    required this.focus,
    required this.label,
    required this.labelColor,
  });

  final int value;
  final int max;
  final double thumb;
  final Color active;
  final Color inactive;
  final bool focus;
  final String? label;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height - 14;
    final left = thumb;
    final right = size.width - thumb;
    final x = max <= 0 ? right : left + (right - left) * value / max;
    final line = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(Offset(left, y), Offset(right, y), line..color = inactive)
      ..drawLine(Offset(left, y), Offset(x, y), line..color = active);
    if (max > 0 && max <= 200) {
      final tick = Paint()..color = active.withValues(alpha: 0.5);
      for (var i = 0; i <= max; i++) {
        canvas.drawCircle(Offset(left + (right - left) * i / max, y), 1, tick);
      }
    }
    if (focus) {
      canvas.drawCircle(Offset(x, y), thumb + 4, Paint()..color = active.withValues(alpha: 0.2));
    }
    canvas.drawCircle(Offset(x, y), thumb, Paint()..color = active);
    final text = label;
    if (text != null) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(color: labelColor, fontSize: LuciaText.small),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final box = Rect.fromCenter(
        center: Offset(x.clamp(painter.width / 2 + 6, size.width - painter.width / 2 - 6), y - 20),
        width: painter.width + 12,
        height: painter.height + 4,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(4)),
        Paint()..color = active,
      );
      painter
        ..paint(canvas, box.topLeft + const Offset(6, 2))
        ..dispose();
    }
  }

  @override
  bool shouldRepaint(_SliderPainter old) =>
      old.value != value ||
      old.max != max ||
      old.active != active ||
      old.focus != focus ||
      old.label != label;
}

/// A titled area of the panel: a small heading (with an optional dimmer
/// [note] and [actions] on the right) above [child], which fills the rest.
class PanelSection extends StatelessWidget {
  const PanelSection({
    super.key,
    required this.title,
    required this.child,
    this.note,
    this.actions = const [],
  });

  final String title;
  final String? note;
  final List<Widget> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, actions.isEmpty ? 10 : 4, actions.isEmpty ? 16 : 8, actions.isEmpty ? 6 : 0),
          child: Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: LuciaText.small,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (note != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    note!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: LuciaText.small, color: colors.outline),
                  ),
                ),
              ],
              if (actions.isNotEmpty) ...[
                const Spacer(),
                ...actions,
              ],
            ],
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

/// One line in a list: optional leading text (or [leadingWidget]), a title
/// and a dimmer subtitle, optional trailing text and widgets, and
/// [details] below when given. Focusable and clickable when [onTap] is
/// given; [onKey] then gets the keys pressed while it has focus.
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.subtitleLines,
    this.leading,
    this.leadingWidget,
    this.trailing,
    this.trailingWidgets = const [],
    this.subtitleColor,
    this.details,
    this.selected = false,
    this.onTap,
    this.onKey,
    this.semanticLabel,
  });

  final String title;
  final String subtitle;
  final int subtitleLines;
  final String? leading;
  final Widget? leadingWidget;
  final String? trailing;
  final List<Widget> trailingWidgets;
  final Color? subtitleColor;
  final Widget? details;
  final bool selected;
  final VoidCallback? onTap;
  final KeyEventResult Function(KeyEvent event)? onKey;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    final emphasis = selected ? colors.primary : colors.onSurface;
    Widget content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (leadingWidget != null) ...[
                leadingWidget!,
                const SizedBox(width: 8),
              ] else if (leading != null)
                SizedBox(
                  width: 44,
                  child: Text(leading!, style: TextStyle(color: emphasis)),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: TextStyle(color: emphasis, fontWeight: FontWeight.w500)),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: subtitleLines,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: subtitleColor ?? colors.onSurfaceVariant,
                          fontSize: LuciaText.small,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                Text(
                  trailing!,
                  style: TextStyle(color: colors.onSurfaceVariant, fontSize: LuciaText.small),
                ),
              ],
              if (trailingWidgets.isNotEmpty) ...[
                const SizedBox(width: 8),
                // Mouse targets; the keyboard uses the row's own keys.
                ExcludeFocusTraversal(child: Row(mainAxisSize: MainAxisSize.min, children: trailingWidgets)),
              ],
            ],
          ),
          if (details != null)
            Padding(
              padding: EdgeInsets.only(top: 6, left: leading != null ? 44 : 0),
              child: details,
            ),
        ],
      ),
    );
    if (onTap == null) return content;
    content = Clickable(onTap: onTap, selected: selected, label: semanticLabel, child: content);
    final keys = onKey;
    if (keys == null) return content;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => keys(event),
      child: content,
    );
  }
}

/// What an empty list shows: [title], and a dimmer [hint] on what to do.
class EmptyState extends StatelessWidget {
  const EmptyState(this.title, {super.key, this.hint});

  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, textAlign: TextAlign.center, style: TextStyle(color: colors.onSurfaceVariant)),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.outline, fontSize: LuciaText.small),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A full-width message line: the link status or an error, with optional
/// copy and dismiss buttons.
class MessageBar extends StatelessWidget {
  const MessageBar({
    super.key,
    required this.message,
    required this.background,
    required this.foreground,
    this.title,
    this.onDismiss,
    this.onCopy,
  });

  final String? title;
  final String message;
  final Color background;
  final Color foreground;
  final VoidCallback? onDismiss;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: ColoredBox(
          color: background,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 8, onDismiss == null && onCopy == null ? 16 : 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (title != null)
                        Text(title!, style: TextStyle(color: foreground, fontWeight: FontWeight.w600)),
                      Text(message, style: TextStyle(color: foreground)),
                    ],
                  ),
                ),
                if (onCopy != null)
                  IconButton(
                    key: const Key('copy-error'),
                    hint: 'Copy',
                    glyph: Glyph.copy,
                    color: foreground,
                    background: background,
                    size: 28,
                    onPressed: onCopy,
                  ),
                if (onDismiss != null)
                  IconButton(
                    key: const Key('dismiss-error'),
                    hint: 'Dismiss',
                    glyph: Glyph.close,
                    color: foreground,
                    background: background,
                    size: 28,
                    onPressed: onDismiss,
                  ),
              ],
            ),
          ),
        ),
      );
}

/// A row of tabs; [onSelect] gets the index of the tab clicked.
class TabStrip extends StatelessWidget {
  const TabStrip({super.key, required this.labels, required this.selected, required this.onSelect});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < labels.length; i++)
          Semantics(
            selected: i == selected,
            child: Clickable(
              key: Key('tab-$i'),
              onTap: () => onSelect(i),
              label: labels[i],
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      width: 2,
                      color: i == selected ? colors.primary : const Color(0x00000000),
                    ),
                  ),
                ),
                child: Text(
                  labels[i],
                  style: TextStyle(
                    color: i == selected ? colors.primary : colors.onSurfaceVariant,
                    fontWeight: i == selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A one-line filter box: a search glyph, the text, a hint while empty and
/// a clear button while not.
class FilterField extends StatefulWidget {
  const FilterField({
    super.key,
    required this.controller,
    required this.focusNode,
    this.hint = 'Filter',
    this.width = 220,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final double width;

  @override
  State<FilterField> createState() => _FilterFieldState();
}

class _FilterFieldState extends State<FilterField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    widget.focusNode.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    widget.focusNode.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    final focused = widget.focusNode.hasFocus;
    final empty = widget.controller.text.isEmpty;
    final style = TextStyle(color: colors.onSurface, fontSize: LuciaText.body);
    return Semantics(
      textField: true,
      label: widget.hint,
      child: Container(
        width: widget.width,
        height: 30,
        decoration: BoxDecoration(
          color: colors.surfaceHigh.withValues(alpha: colors.isDark ? 0.5 : 0.6),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: focused ? colors.primary : const Color(0x00000000)),
        ),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 28,
              child: CustomPaint(painter: _GlyphPainter(Glyph.search, colors.onSurfaceVariant)),
            ),
            Expanded(
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  if (empty)
                    IgnorePointer(
                      child: Text(
                        widget.hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.copyWith(color: colors.outline),
                      ),
                    ),
                  EditableText(
                    key: const Key('filter'),
                    controller: widget.controller,
                    focusNode: widget.focusNode,
                    style: style,
                    cursorColor: colors.primary,
                    backgroundCursorColor: colors.outline,
                    selectionColor: colors.primary.withValues(alpha: 0.3),
                    maxLines: 1,
                  ),
                ],
              ),
            ),
            if (!empty)
              IconButton(
                key: const Key('clear-filter'),
                hint: 'Clear filter',
                glyph: Glyph.close,
                size: 26,
                onPressed: widget.controller.clear,
              )
            else
              const SizedBox(width: 10),
          ],
        ),
      ),
    );
  }
}

/// A small colored label: a status such as `fresh` or `error`.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label, required this.color, this.width});

  final String label;
  final Color color;

  /// A fixed width, so chips in a list line up.
  final double? width;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(color: color, fontSize: LuciaText.small - 1, fontWeight: FontWeight.w600),
        ),
      );
}

/// A small outlined text button, for row and section actions.
class SmallTextButton extends StatelessWidget {
  const SmallTextButton({super.key, required this.label, required this.onPressed, this.color, this.hint});

  final String label;
  final VoidCallback? onPressed;

  /// The text color; [LuciaColors.primary] when null.
  final Color? color;

  /// A longer description, shown on hover.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    final foreground = onPressed == null ? colors.outline : color ?? colors.primary;
    final button = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Clickable(
        onTap: onPressed,
        label: hint ?? label,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: foreground.withValues(alpha: 0.5)),
          ),
          child: Text(label, style: TextStyle(color: foreground, fontSize: LuciaText.small)),
        ),
      ),
    );
    return hint == null ? button : Hint(message: hint!, child: button);
  }
}

/// A short duration as the panel shows it: `180 ms`, `1.2 s`, `12 s`,
/// `3 min`, `2 h`.
String shortDuration(num ms) {
  if (ms < 1000) return '${ms.round()} ms';
  if (ms < 10000) return '${(ms / 1000).toStringAsFixed(1)} s';
  if (ms < 60000) return '${(ms / 1000).floor()} s';
  if (ms < 3600000) return '${(ms / 60000).floor()} min';
  if (ms < 86400000) return '${(ms / 3600000).floor()} h';
  return '${(ms / 86400000).floor()} d';
}

/// [text] with a leading `Bad state: ` / `Exception: ` and the like
/// removed: how the panel shows an error.
String describeError(Object error) {
  const prefixes = ['Bad state: ', 'Exception: ', 'Invalid argument(s): '];
  String strip(String text) {
    for (final prefix in prefixes) {
      if (text.startsWith(prefix)) return text.substring(prefix.length);
    }
    return text;
  }

  final text = strip('$error');
  // A service extension's own error: `ext.lucia.queryAction: Bad state: ...`.
  final call = RegExp(r'^ext\.lucia\.\w+: ').firstMatch(text);
  return call == null ? text : strip(text.substring(call.end));
}
