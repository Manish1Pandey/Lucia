// The default storage on a platform with neither files nor a browser.
import '../core.dart';

/// Whether this program runs under `flutter test`.
const bool runningFlutterTest = false;

/// The storage Lucia opens when `Lucia.storage` is not set: none here.
LuciaStorage? openDefaultStorage() => null;
