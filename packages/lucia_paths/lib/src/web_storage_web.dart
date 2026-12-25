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
  _moveOldItems();
  return storage;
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
