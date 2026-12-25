import 'dart:convert';
import 'dart:js_interop';

import '../core.dart';

@JS('localStorage')
external _JsStorage get _localStorage;

/// The browser's `Storage` object (`localStorage`).
extension type _JsStorage._(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
  external void removeItem(String key);
  external String? key(int index);
  external int get length;
}

/// Keeps `Persist` state in the browser's `localStorage` (FEATURE_PARITY
/// row 98): it survives reloads and restarts, per site, and works with no
/// setup.
///
/// ```dart
/// Lucia.storage = WebStorage();
/// // or the right one for the platform:  Lucia.storage = await openStorage(directory: path);
/// ```
///
/// Each key is saved as one `localStorage` item named `<prefix><key>`, so
/// reads are immediate (as `LuciaStorage` needs) and several apps on one
/// site stay apart with different [prefix]es. Browsers allow about 5 MB
/// per site; a write that does not fit completes with an error, which
/// Lucia reports as `<persist>`. The data is readable by any script on the
/// site: wrap this in `CipherStorage` for secrets. For more data than
/// that, use `IndexedDbStorage`. A private window may
/// refuse `localStorage`; creating the storage then throws a [StateError].
final class WebStorage implements ClearableStorage {
  /// Uses `localStorage` with item names starting with [prefix].
  WebStorage({String prefix = 'lucia:'}) : _prefix = prefix {
    try {
      final probe = '${prefix}__probe';
      _localStorage.setItem(probe, '1');
      _localStorage.removeItem(probe);
    } catch (error) {
      throw StateError('This browser does not allow localStorage: $error');
    }
    _register(prefix);
  }

  /// The `localStorage` item listing every prefix a [WebStorage] used on
  /// this site, so [clear] can leave the items of a longer prefix alone
  /// (`'lucia:'` and `'lucia:admin:'`) even when that storage is not open.
  static const String _prefixesItem = '\u0000lucia.webStoragePrefixes';

  static List<String> _prefixes() {
    try {
      final text = _localStorage.getItem(_prefixesItem);
      if (text == null) return const [];
      final list = jsonDecode(text);
      return list is List
          ? [
              for (final p in list)
                if (p is String) p,
            ]
          : const [];
    } catch (_) {
      return const [];
    }
  }

  static void _register(String prefix) {
    try {
      final known = _prefixes();
      if (known.contains(prefix)) return;
      _localStorage.setItem(_prefixesItem, jsonEncode([...known, prefix]));
    } catch (_) {
      // Only [clear] uses the list; storing still works without it.
    }
  }

  /// Same as [WebStorage.new], as a future: the same call shape as
  /// `FileStorage.open`.
  static Future<WebStorage> open({String prefix = 'lucia:'}) =>
      Future<WebStorage>.sync(() => WebStorage(prefix: prefix));

  final String _prefix;

  @override
  Object? read(String key) {
    final String? text;
    try {
      text = _localStorage.getItem('$_prefix$key');
    } catch (_) {
      return null;
    }
    if (text == null) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      // Damaged by something else: drop it, state starts fresh.
      try {
        _localStorage.removeItem('$_prefix$key');
      } catch (_) {}
      return null;
    }
  }

  @override
  Future<void> write(String key, Object? value) {
    try {
      _localStorage.setItem('$_prefix$key', jsonEncode(value));
      return Future<void>.value();
    } catch (error, stackTrace) {
      return Future<void>.error(
        StateError('localStorage refused "$key" (full or blocked): $error'),
        stackTrace,
      );
    }
  }

  @override
  Future<void> delete(String key) {
    try {
      _localStorage.removeItem('$_prefix$key');
      return Future<void>.value();
    } catch (error, stackTrace) {
      return Future<void>.error(error, stackTrace);
    }
  }

  /// Removes every item that starts with this storage's prefix (other
  /// items of the site are left alone). Items of another [WebStorage]
  /// whose prefix starts with this one (`'lucia:admin:'` under the default
  /// `'lucia:'`) are kept too, so such a key of this storage (`'admin:y'`)
  /// is not cleared: avoid keys that start with another storage's prefix.
  @override
  Future<void> clear() {
    try {
      final others = [
        for (final p in _prefixes())
          if (p.length > _prefix.length && p.startsWith(_prefix)) p,
      ];
      final names = <String>[];
      for (var i = 0; i < _localStorage.length; i++) {
        final name = _localStorage.key(i);
        if (name != null &&
            name != _prefixesItem &&
            name.startsWith(_prefix) &&
            !others.any(name.startsWith)) {
          names.add(name);
        }
      }
      for (final name in names) {
        _localStorage.removeItem(name);
      }
      return Future<void>.value();
    } catch (error, stackTrace) {
      return Future<void>.error(error, stackTrace);
    }
  }
}
