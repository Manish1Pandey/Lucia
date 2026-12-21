import '../core.dart';
import 'web_storage_impl.dart';

/// See `openStorage` in `lucia.dart`. This is the version for the browser.
Future<LuciaStorage> openStorageImpl({
  String? directory,
  String fileName = 'lucia_state.json',
  String webPrefix = 'lucia:',
}) => WebStorage.open(prefix: webPrefix);
