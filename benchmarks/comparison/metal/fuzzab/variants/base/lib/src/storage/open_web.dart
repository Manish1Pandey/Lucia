import '../core.dart';
import 'indexed_db_storage_impl.dart';
import 'storage_backend.dart';
import 'web_storage_impl.dart';

/// See `openStorage` in `lucia.dart`. This is the version for the browser.
Future<LuciaStorage> openStorageImpl({
  String? directory,
  String fileName = 'lucia_state.json',
  String webPrefix = 'lucia:',
  WebBackend web = WebBackend.localStorage,
}) => switch (web) {
  WebBackend.localStorage => WebStorage.open(prefix: webPrefix),
  WebBackend.indexedDb => IndexedDbStorage.open(name: 'lucia$webPrefix'),
};
