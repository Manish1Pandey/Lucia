import 'package:flutter/widgets.dart';

import 'package:lucia/src/core.dart';

/// The screen's size without a `BuildContext` (GetX `Get.width`): a
/// store, so a `Watch` that reads it rebuilds when the window is resized
/// or the device rotates.
///
/// ```dart
/// Watch((_) => Text(LuciaScreen.size.state.width > 600 ? 'wide' : 'narrow'))
/// final w = LuciaScreen.size.select((s) => s.width);   // only width
/// ```
///
/// This is the size of the first Flutter view, in logical pixels. For the
/// area inside a particular `MediaQuery` (padding, keyboard insets, a
/// nested view) keep using `MediaQuery.of(context)`.
abstract final class LuciaScreen {
  static _ScreenObserver? _observer;

  /// The first view's size in logical pixels, as a store. `Size.zero`
  /// while the platform has no view yet.
  static Readable<Size> get size => (_observer ??= _ScreenObserver()).cell;

  /// The first view's device pixel ratio, as a store.
  static Readable<double> get pixelRatio =>
      (_observer ??= _ScreenObserver()).ratio;
}

/// Whether [store] is one of [LuciaScreen]'s app-lifetime cells, which
/// test cleanup (`StoreTracker`) must not dispose. Internal: not exported.
bool isLuciaScreenStore(Object? store) {
  final observer = LuciaScreen._observer;
  return observer != null &&
      (identical(store, observer.cell) || identical(store, observer.ratio));
}

class _ScreenObserver with WidgetsBindingObserver {
  _ScreenObserver() {
    WidgetsFlutterBinding.ensureInitialized().addObserver(this);
    _read();
  }

  final Cell<Size> cell = Cell(Size.zero, label: 'LuciaScreen.size');
  final Cell<double> ratio = Cell(1, label: 'LuciaScreen.pixelRatio');

  void _read() {
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    if (view == null) return;
    cell.set(view.physicalSize / view.devicePixelRatio);
    ratio.set(view.devicePixelRatio);
  }

  @override
  void didChangeMetrics() => _read();
}
