/// `lucia_lint`: IDE diagnostics and quick fixes for Lucia.
///
/// Enable it in `analysis_options.yaml`; the analysis server loads the
/// plugin from `package:lucia_lint/main.dart`:
///
/// ```yaml
/// plugins:
///   lucia_lint: ^0.8.0
/// ```
///
/// This library exposes the plugin, its rules and its quick fixes, for
/// tools and tests that use them directly.
library;

export 'main.dart';
