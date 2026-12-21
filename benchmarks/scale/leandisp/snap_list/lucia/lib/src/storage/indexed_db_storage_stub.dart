import '../core.dart';

/// IndexedDB storage for `Persist` stores. Only works in a browser build:
/// here `open` fails with an [UnsupportedError]. Use `FileStorage` or
/// `MemoryStorage` outside the browser, or `openStorage`.
final class IndexedDbStorage implements ClearableStorage {
  IndexedDbStorage._();

  /// Not available outside a browser.
  static Future<IndexedDbStorage> open({
    String name = 'lucia',
    String store = 'state',
  }) => Future<IndexedDbStorage>.error(
    UnsupportedError('IndexedDbStorage needs a browser (a web build).'),
  );

  @override
  Object? read(String key) => throw UnimplementedError();

  @override
  Future<void> write(String key, Object? value) => throw UnimplementedError();

  @override
  Future<void> delete(String key) => throw UnimplementedError();

  @override
  Future<void> clear() => throw UnimplementedError();
}
