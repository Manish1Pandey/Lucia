import '../core.dart';

/// Browser storage for `Persist` stores. Only works in a browser build:
/// here (no browser) creating one throws [UnsupportedError]. Use
/// `FileStorage` or [MemoryStorage] outside the browser, or [openStorage]
/// to get the right one.
final class WebStorage implements ClearableStorage {
  /// Not available outside a browser.
  WebStorage({String prefix = 'lucia:'}) {
    throw UnsupportedError(
      'WebStorage needs a browser (a web build). Use FileStorage or '
      'MemoryStorage here, or openStorage().',
    );
  }

  /// Not available outside a browser.
  static Future<WebStorage> open({String prefix = 'lucia:'}) =>
      Future<WebStorage>.sync(() => WebStorage(prefix: prefix));

  @override
  Object? read(String key) => throw UnimplementedError();

  @override
  Future<void> write(String key, Object? value) => throw UnimplementedError();

  @override
  Future<void> delete(String key) => throw UnimplementedError();

  @override
  Future<void> clear() => throw UnimplementedError();
}
