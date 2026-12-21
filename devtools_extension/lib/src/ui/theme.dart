import 'package:flutter/widgets.dart';

/// The panel's colors: DevTools' own light and dark palettes, so the panel
/// looks like the rest of DevTools.
@immutable
final class LuciaColors {
  const LuciaColors({
    required this.isDark,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.errorContainer,
    required this.onErrorContainer,
    required this.surface,
    required this.onSurface,
    required this.surfaceHigh,
    required this.onSurfaceVariant,
    required this.outline,
  });

  static const light = LuciaColors(
    isDark: false,
    primary: Color(0xFF195BB9),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFD8E2FF),
    onPrimaryContainer: Color(0xFF001A41),
    errorContainer: Color(0xFFFFDAD5),
    onErrorContainer: Color(0xFF410002),
    surface: Color(0xFFFFFFFF),
    onSurface: Color(0xFF1B1B1F),
    surfaceHigh: Color(0xFFE1E2EC),
    onSurfaceVariant: Color(0xFF44474F),
    outline: Color(0xFF75777F),
  );

  static const dark = LuciaColors(
    isDark: true,
    primary: Color(0xFFADC6FF),
    onPrimary: Color(0xFF002E69),
    primaryContainer: Color(0xFF004494),
    onPrimaryContainer: Color(0xFFD8E2FF),
    errorContainer: Color(0xFF930009),
    onErrorContainer: Color(0xFFFFDAD5),
    surface: Color(0xFF1B1B1F),
    onSurface: Color(0xFFC7C6CA),
    surfaceHigh: Color(0xFF44474F),
    onSurfaceVariant: Color(0xFFC4C6D0),
    outline: Color(0xFF8E9099),
  );

  /// The palette for DevTools' theme, with the background an IDE passed in
  /// (`backgroundColor=` in the URL) when it suits that theme, as DevTools
  /// does.
  static LuciaColors forTheme({required bool dark, String? ideBackground}) {
    final base = dark ? LuciaColors.dark : LuciaColors.light;
    final background = parseCssHexColor(ideBackground);
    if (background == null) return base;
    final luminance = background.computeLuminance();
    final suits = dark ? luminance <= 0.12 : luminance >= 0.88;
    return suits ? base.withSurface(background) : base;
  }

  final bool isDark;
  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color errorContainer;
  final Color onErrorContainer;
  final Color surface;
  final Color onSurface;
  final Color surfaceHigh;
  final Color onSurfaceVariant;
  final Color outline;

  /// Thin lines between areas.
  Color get divider => outline.withValues(alpha: 0.35);

  /// A hovered row or button.
  Color get hover => onSurface.withValues(alpha: 0.06);

  /// The selected row.
  Color get selected => primary.withValues(alpha: 0.16);

  /// Good news: fresh data, an online queue.
  Color get success => isDark ? const Color(0xFF81C995) : const Color(0xFF1E7D32);

  /// Needs attention soon: stale data, an offline queue.
  Color get warning => isDark ? const Color(0xFFF2C14E) : const Color(0xFF8A5A00);

  /// Something failed: error text and chips.
  Color get error => isDark ? const Color(0xFFFFB4AB) : const Color(0xFFBA1A1A);

  LuciaColors withSurface(Color surface) => LuciaColors(
    isDark: isDark,
    primary: primary,
    onPrimary: onPrimary,
    primaryContainer: primaryContainer,
    onPrimaryContainer: onPrimaryContainer,
    errorContainer: errorContainer,
    onErrorContainer: onErrorContainer,
    surface: surface,
    onSurface: onSurface,
    surfaceHigh: surfaceHigh,
    onSurfaceVariant: onSurfaceVariant,
    outline: outline,
  );

  @override
  bool operator ==(Object other) =>
      other is LuciaColors && other.isDark == isDark && other.surface == surface;

  @override
  int get hashCode => Object.hash(isDark, surface);
}

/// Parses `#rgb`, `#rgba`, `#rrggbb` or `#rrggbbaa` (alpha last, as in
/// CSS); null when [input] is null or not a color.
Color? parseCssHexColor(String? input) {
  if (input == null) return null;
  var hex = input.replaceAll('%23', '').replaceAll('#', '');
  if (hex.length == 3 || hex.length == 4) {
    hex = hex.split('').map((c) => '$c$c').join();
  }
  if (hex.length == 6) hex = '${hex}ff';
  if (hex.length != 8) return null;
  final value = int.tryParse('${hex.substring(6)}${hex.substring(0, 6)}', radix: 16);
  return value == null ? null : Color(value);
}

/// Gives the subtree the panel's colors.
class LuciaTheme extends InheritedWidget {
  const LuciaTheme({super.key, required this.colors, required super.child});

  final LuciaColors colors;

  static LuciaColors of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LuciaTheme>()?.colors ??
      LuciaColors.dark;

  @override
  bool updateShouldNotify(LuciaTheme oldWidget) => colors != oldWidget.colors;
}

/// Text sizes, close to DevTools' dense layout.
abstract final class LuciaText {
  static const double body = 13;
  static const double small = 12;
  static const double title = 15;
}
