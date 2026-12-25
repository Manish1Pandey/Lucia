// The browser storage behind `storageInAppData` (lucia_paths.dart), kept
// the same as flutter_lucia's web `FileStorage`: the default name is
// Lucia's own default storage (`lucia:<key>`), other names use
// `lucia:<fileName>:<key>` and are listed in `lucia-file-storage-names`
// so that clearing the default storage leaves them alone.
import 'dart:convert';
import 'dart:js_interop';

import 'package:lucia/lucia.dart' show WebStorage;

const String _defaultName = 'lucia_state.json';
const String _namesItem = 'lucia-file-storage-names';

/// Opens the `localStorage` storage for [fileName].
WebStorage openWebStorage(String fileName) {
  if (fileName != _defaultName) {
    final storage = WebStorage(prefix: 'lucia:$fileName:');
    _register(fileName);
    return storage;
  }
  final storage = WebStorage();
  // Before the move: afterwards the moved items look like the others.
  _registerOldNames();
  _moveOldItems();
  return storage;
}

/// lucia_paths 0.8.1 saved a named storage's items as
/// `lucia:<fileName>:<key>` without listing the name anywhere, so the
/// default storage's clear (prefix `lucia:`) would remove them.
///
/// The only sure sign of 0.8.1 is its default storage's items
/// (`lucia:lucia_state.json:<key>`), which [_moveOldItems] then moves and
/// removes, so this runs once. Only then, while 0.8.1's default storage
/// did not own `lucia:<key>` items, each other `lucia:<fileName>:` group
/// is listed like a named storage opened now, so that clear leaves it
/// alone. A group whose name is the first segment of a key being moved
/// (`lucia:lucia_state.json:cart.items:user1` becomes
/// `lucia:cart.items:user1`) belongs to the default storage and is skipped.
/// Without that sign nothing is listed: any `lucia:a.b:c` item may be a
/// default storage key such as `a.b:c`, which clear must remove.
void _registerOldNames() {
  try {
    const old = 'lucia:$_defaultName:';
    final found = <String>{};
    final moving = <String>{};
    var sawOld = false;
    for (var i = 0; i < _localStorage.length; i++) {
      final name = _localStorage.key(i);
      if (name == null) continue;
      if (name.startsWith(old)) {
        sawOld = true;
        final rest = name.substring(old.length);
        final end = rest.indexOf(':');
        if (end > 0) moving.add(rest.substring(0, end));
        continue;
      }
      if (!name.startsWith('lucia:')) continue;
      final end = name.indexOf(':', 6);
      if (end <= 6) continue;
      found.add(name.substring(6, end));
    }
    if (!sawOld) return;
    for (final fileName in found.difference(moving)) {
      WebStorage(prefix: 'lucia:$fileName:');
      _register(fileName);
    }
  } catch (_) {
    // A full or refused localStorage: nothing more can be listed.
  }
}

/// Items an older version saved as `lucia:lucia_state.json:<key>` move to
/// `lucia:<key>` (an item already there wins).
void _moveOldItems() {
  try {
    const old = 'lucia:$_defaultName:';
    final names = <String>[];
    for (var i = 0; i < _localStorage.length; i++) {
      final name = _localStorage.key(i);
      if (name != null && name.startsWith(old)) names.add(name);
    }
    for (final name in names) {
      final target = 'lucia:${name.substring(old.length)}';
      final value = _localStorage.getItem(name);
      if (_localStorage.getItem(target) == null && value != null) {
        _localStorage.setItem(target, value);
      }
      _localStorage.removeItem(name);
    }
  } catch (_) {
    // A full or refused localStorage: the old items stay where they are.
  }
}

void _register(String fileName) {
  try {
    final text = _localStorage.getItem(_namesItem);
    final decoded = text == null ? null : jsonDecode(text);
    final names = [
      if (decoded is List)
        for (final name in decoded)
          if (name is String) name,
    ];
    if (names.contains(fileName)) return;
    _localStorage.setItem(_namesItem, jsonEncode([...names, fileName]));
  } catch (_) {
    // A full or refused localStorage: the storage itself still works.
  }
}

@JS('localStorage')
external _LocalStorage get _localStorage;

extension type _LocalStorage._(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
  external void removeItem(String key);
  external String? key(int index);
  external int get length;
}
