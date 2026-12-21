import 'package:material_ui/material_ui.dart';

/// LangChain-style palette: dark navy surfaces, teal-to-violet accent.
abstract final class Palette {
  static const background = Color(0xFF07090D);
  static const surface = Color(0xFF0E1218);
  static const raised = Color(0xFF151B24);
  static const line = Color(0xFF232B38);
  static const text = Color(0xFFE8EDF5);
  static const muted = Color(0xFF8A96A8);
  static const teal = Color(0xFF2FE3C8);
  static const violet = Color(0xFF7C66FF);
  static const danger = Color(0xFFFF6B81);
  static const warning = Color(0xFFFFC46B);

  static const gradient = LinearGradient(
    colors: [teal, violet],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static Color status(int index) => [muted, warning, teal][index];
}

/// Which accent leads.
enum Accent { teal, violet }

const heading = 'Manrope';
const body = 'Inter';
const mono = 'JetBrainsMono';

ThemeData buildTheme(Accent accent) {
  final primary = accent == Accent.teal ? Palette.teal : Palette.violet;
  final secondary = accent == Accent.teal ? Palette.violet : Palette.teal;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: primary,
        brightness: Brightness.dark,
      ).copyWith(
        primary: primary,
        secondary: secondary,
        surface: Palette.surface,
        onSurface: Palette.text,
        error: Palette.danger,
      );
  const base = TextStyle(fontFamily: body, color: Palette.text);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.background,
    fontFamily: body,
    textTheme: TextTheme(
      displaySmall: base.copyWith(
        fontFamily: heading,
        fontWeight: FontWeight.w800,
        fontSize: 34,
      ),
      headlineSmall: base.copyWith(
        fontFamily: heading,
        fontWeight: FontWeight.w800,
        fontSize: 24,
      ),
      titleLarge: base.copyWith(
        fontFamily: heading,
        fontWeight: FontWeight.w700,
        fontSize: 20,
      ),
      titleMedium: base.copyWith(
        fontFamily: heading,
        fontWeight: FontWeight.w700,
        fontSize: 16,
      ),
      bodyLarge: base.copyWith(fontSize: 15, height: 1.45),
      bodyMedium: base.copyWith(fontSize: 14, height: 1.4),
      bodySmall: base.copyWith(fontSize: 12, color: Palette.muted),
      labelLarge: base.copyWith(fontWeight: FontWeight.w600, fontSize: 14),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.raised,
      hintStyle: const TextStyle(color: Palette.muted),
      labelStyle: const TextStyle(color: Palette.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Palette.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Palette.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: primary, width: 1.5),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Palette.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Palette.line),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Palette.surface,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Palette.raised,
      contentTextStyle: base,
      actionTextColor: primary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Palette.line),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      },
    ),
  );
}
