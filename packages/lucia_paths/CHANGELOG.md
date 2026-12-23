<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_paths-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_paths-light.png" alt="Lucia" width="160">
  </picture>
</p>

## 0.8.1

- The logo in the README shows on pub.dev.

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
