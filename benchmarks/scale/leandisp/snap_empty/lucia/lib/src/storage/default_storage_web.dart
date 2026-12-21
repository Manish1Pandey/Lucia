// The default storage in a browser: localStorage, as `openStorage()`.
import '../core.dart';
import 'web_storage_impl.dart';

/// Whether this program runs under `flutter test`. In a browser the
/// environment cannot be read; tests are found by their zone instead.
const bool runningFlutterTest = false;

/// The storage Lucia opens when `Lucia.storage` is not set.
LuciaStorage? openDefaultStorage() => WebStorage();
