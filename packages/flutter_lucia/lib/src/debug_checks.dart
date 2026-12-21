import 'package:flutter/widgets.dart';

import 'package:lucia/src/core.dart';

/// Debug-only beginner checks: plain-words warnings for two common
/// mistakes that otherwise fail silently.
///
/// * A store read in a widget's `build` outside `Watch`: the widget does
///   not update when the store changes.
/// * A store changed inside a widget's `build`.
///
/// Called (inside an `assert`) by `Scope`, `Watch`, `React`,
/// `context.of` and `StoreRef.of`, so profile and release builds never
/// install the checks and pay nothing. Not exported from
/// `flutter_lucia.dart`.
bool debugInstallLuciaChecks() {
  if (_installed) return true;
  _installed = true;
  debugUntrackedReadHook = _onUntrackedRead;
  debugChangeHook = _onChange;
  return true;
}

bool _installed = false;
final Set<String> _warnedRead = {};
final Set<String> _warnedChange = {};

/// Forgets which store types were already warned about, so a test can see
/// the warning again. Not exported from `flutter_lucia.dart`.
@visibleForTesting
void debugResetLuciaChecks() {
  _warnedRead.clear();
  _warnedChange.clear();
}

/// The store's type, with its label when it has one: `Cell<int> 'count'`.
String _name(Readable<Object?> source) {
  final label = source is Store<Object?>
      ? source.label
      : source is MapCell<Object?, Object?>
      ? source.label
      : null;
  return label == null
      ? '${luciaShownType(source)}'
      : "${luciaShownType(source)} '$label'";
}

/// Whether a widget tree is being built right now (cheap; checked first).
bool _building() {
  final owner = WidgetsBinding.instance.buildOwner;
  return owner != null && owner.debugBuilding;
}

void _onUntrackedRead(Readable<Object?> source) {
  if (!_building()) return;
  final name = _name(source);
  if (_warnedRead.contains(name)) return;
  if (!_calledFromBuild(watchCounts: false)) return;
  _warnedRead.add(name);
  // A Cell or a lean cell is read with `.value`, any other store with
  // `.state`.
  final isCell =
      source is Cell<Object?> ||
      source is LeanIntCell ||
      source is LeanDoubleCell ||
      source is LeanBoolCell ||
      source is LeanStringCell ||
      source is LeanCell<Object?>;
  final read = isCell ? 'cell.value' : 'store.state';
  final once = isCell ? 'cell.peek' : 'store.peek';
  Lucia.logger.w(
    'Lucia: $name was read while building a widget, but not inside Watch, '
    'so this screen will not update when $name changes. Wrap the part '
    "that shows it: Watch((context) => Text('\${$read}')). "
    'If you meant to read it only once, use $once instead.',
  );
}

void _onChange(Readable<Object?> store) {
  if (!_building()) return;
  final name = _name(store);
  if (_warnedChange.contains(name)) return;
  if (!_calledFromBuild(watchCounts: true)) return;
  _warnedChange.add(name);
  Lucia.logger.w(
    'Lucia: $name was changed while the screen was being built. Change it '
    'in a button press (onTap, onPressed) or in initState, not inside '
    'build.',
  );
}

/// Whether the calling code runs directly inside a widget's `build` method
/// (a `StatelessWidget.build`, `State.build` or `Builder` builder; with
/// [watchCounts], also a
/// `Watch` builder), not in `initState`, `didChangeDependencies`, a
/// `Scope` creating a store, a `ValueListenableBuilder`-style builder or
/// any other framework callback.
///
/// Reads the call stack: walking up from the caller, the first frame that
/// belongs to Flutter or to Lucia's widget packages decides. Unknown stack
/// formats (the web) answer false, so the checks never warn wrongly.
bool _calledFromBuild({required bool watchCounts}) {
  for (final line in StackTrace.current.toString().split('\n')) {
    final open = line.indexOf(' (package:');
    if (open < 0) continue;
    final location = line.substring(open + 2);
    if (location.startsWith('package:flutter_lucia/src/debug_checks.dart')) {
      continue;
    }
    final framework = location.startsWith('package:flutter/');
    final lucia =
        location.startsWith('package:flutter_lucia/') ||
        location.startsWith('package:lucia_');
    if (!framework && !lucia) continue;
    final member = line.substring(0, open).trimRight();
    if (framework) {
      // A `Builder` / `StatefulBuilder` builder is a build method too: it
      // rebuilds only with its parent (or its own setState), never because
      // a store changed.
      return member.endsWith(' StatelessElement.build') ||
          member.endsWith(' StatefulElement.build') ||
          member.endsWith(' Builder.build') ||
          member.endsWith(' _StatefulBuilderState.build');
    }
    // Tracked builds: `Watch` (and the builder of `Watch.child`), and the
    // `WatchWidget` / `WatchStatefulWidget` elements that call `build`.
    if (location.startsWith('package:flutter_lucia/src/watch_widget.dart')) {
      if (member.endsWith(' TrackedCore.run')) continue;
      return member.endsWith(' _WatchElement._build') ||
          member.endsWith(' _WatchStatefulElement._build');
    }
    return watchCounts &&
        location.startsWith('package:flutter_lucia/src/watch.dart') &&
        (member.endsWith(' _WatchState.build') ||
            member.contains(' _WatchState._withChild'));
  }
  return false;
}
