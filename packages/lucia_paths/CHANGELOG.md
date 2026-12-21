## 0.8.0

First release.

- `appDataDirectory()` and `cacheDirectory()`: the app's own folders on
  Android (Kotlin), iOS and macOS (Swift), Linux and Windows (Dart).
- `fileStorageInAppData()`: opens Lucia's `FileStorage` in the app data
  folder in one call.
- `storageInAppData()`: the storage that works on each platform for
  `Lucia.storage`: `FileStorage` in the app data folder, browser
  `localStorage` (`WebStorage`) on the web.
- No dependencies beyond the Flutter SDK and `lucia`.
