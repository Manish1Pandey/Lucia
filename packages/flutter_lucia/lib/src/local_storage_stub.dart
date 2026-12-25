// Off the web there is no `localStorage`: every call throws, which the web
// `FileStorage` (no_storage.dart) never reaches outside a browser.

/// Stand-in for the browser's `localStorage`.
LocalStorageApi get localStorageApi =>
    throw UnsupportedError('localStorage exists only in a browser.');

/// Stand-in for the browser's `Storage` object.
abstract final class LocalStorageApi {
  /// The item named [key], or null.
  String? getItem(String key);

  /// Saves [value] as the item named [key].
  void setItem(String key, String value);

  /// Removes the item named [key].
  void removeItem(String key);

  /// The name of the item at [index], or null.
  String? key(int index);

  /// How many items there are.
  int get length;
}
