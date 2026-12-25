// The browser's `localStorage`, for the web `FileStorage` (no_storage.dart).
import 'dart:js_interop';

/// The browser's `localStorage`.
@JS('localStorage')
external LocalStorageApi get localStorageApi;

/// The browser's `Storage` object (`localStorage`).
extension type LocalStorageApi._(JSObject _) implements JSObject {
  /// The item named [key], or null.
  external String? getItem(String key);

  /// Saves [value] as the item named [key].
  external void setItem(String key, String value);

  /// Removes the item named [key].
  external void removeItem(String key);

  /// The name of the item at [index], or null.
  external String? key(int index);

  /// How many items there are.
  external int get length;
}
