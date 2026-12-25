// Platforms without dart:io (the web): inline `Derived` formulas keep their
// code until a hot restart.

/// See `inline_reload_io.dart`.
void reloadInlineFormulas(
  List<Object> Function() live,
  void Function(List<Object> deriveds) use,
) {}

/// See `inline_reload_io.dart`.
List<Object> debugInlineReloadDeriveds() => const [];
