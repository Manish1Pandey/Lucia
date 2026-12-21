// Widgets-only building blocks (no Material, no Cupertino): the app runs on
// the Flutter SDK and Lucia alone.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

/// Colours for light and dark.
final class Palette {
  const Palette._(this.dark);
  final bool dark;

  static const light = Palette._(false);
  static const night = Palette._(true);

  Color get background => dark ? const Color(0xFF101418) : const Color(0xFFF6F7F9);
  Color get surface => dark ? const Color(0xFF1C2228) : const Color(0xFFFFFFFF);
  Color get text => dark ? const Color(0xFFE8ECEF) : const Color(0xFF15191D);
  Color get muted => dark ? const Color(0xFF8A949E) : const Color(0xFF66707A);
  Color get accent => const Color(0xFF2F7D6D);
  Color get danger => const Color(0xFFC0392B);
}

/// The palette in force below.
class PaletteScope extends InheritedWidget {
  const PaletteScope({required this.palette, required super.child, super.key});
  final Palette palette;

  static Palette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaletteScope>()?.palette ??
      Palette.light;

  @override
  bool updateShouldNotify(PaletteScope old) => old.palette != palette;
}

/// A tappable label.
class Btn extends StatelessWidget {
  const Btn(this.label, {required this.onTap, super.key, this.danger = false});
  final String label;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final p = PaletteScope.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.all(3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: onTap == null
              ? p.muted.withValues(alpha: 0.3)
              : (danger ? p.danger : p.accent),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(label, style: const TextStyle(color: Color(0xFFFFFFFF))),
      ),
    );
  }
}

/// A one-line text field bound to a [TextCell].
class CellField extends StatelessWidget {
  const CellField(this.cell, {required this.hint, super.key, this.obscure = false});
  final TextCell cell;
  final String hint;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    final p = PaletteScope.of(context);
    return Watch(
      (_) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(hint, style: TextStyle(color: p.muted, fontSize: 12)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border.all(
                color: cell.error.state == null ? p.muted : p.danger,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: EditableText(
              controller: cell.controller,
              focusNode: cell.focusNode,
              obscureText: obscure,
              style: TextStyle(color: p.text, fontSize: 16),
              cursorColor: p.accent,
              backgroundCursorColor: p.muted,
            ),
          ),
          if (cell.error.state case final e?)
            Text(e, key: ValueKey('error-$hint'), style: TextStyle(color: p.danger)),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

/// A text field with its own controller (not a cell).
class PlainField extends StatefulWidget {
  const PlainField({required this.onChanged, super.key, this.initial = ''});
  final ValueChanged<String> onChanged;
  final String initial;

  @override
  State<PlainField> createState() => _PlainFieldState();
}

class _PlainFieldState extends State<PlainField> {
  late final _c = TextEditingController(text: widget.initial);
  final _f = FocusNode();

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = PaletteScope.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border.all(color: p.muted),
        borderRadius: BorderRadius.circular(6),
      ),
      child: EditableText(
        controller: _c,
        focusNode: _f,
        onChanged: widget.onChanged,
        style: TextStyle(color: p.text, fontSize: 16),
        cursorColor: p.accent,
        backgroundCursorColor: p.muted,
      ),
    );
  }
}

/// A page body with a title.
class KsPage extends StatelessWidget {
  const KsPage({required this.title, required this.children, super.key, this.scroll = true});
  final String title;
  final List<Widget> children;
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final p = PaletteScope.of(context);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: scroll ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Text(title, style: TextStyle(color: p.text, fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        ...children,
      ],
    );
    return ColoredBox(
      color: p.background,
      child: SafeArea(
        child: DefaultTextStyle(
          style: TextStyle(color: p.text, fontSize: 15),
          child: scroll
              ? SingleChildScrollView(padding: const EdgeInsets.all(12), child: body)
              : Padding(padding: const EdgeInsets.all(12), child: body),
        ),
      ),
    );
  }
}
