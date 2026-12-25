<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_paths-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_paths-light.png" alt="Lucia" width="160">
  </picture>
</p>

## Unreleased

- Web: on a site that ran 0.8.1 (its default storage left `lucia:lucia_state.json:<key>` items), the first `storageInAppData()` registers the other `lucia:<fileName>:` groups found then as named storages (any name, with or without a `.`), so clearing the default storage no longer removes the items those named storages saved. Without those 0.8.1 items nothing is registered, so default-storage keys such as `cart.items:user1` are still removed by `clear()` and `Lucia.clearPersisted()`.
- `storageInAppData()` on the web now opens Lucia's default storage (`lucia:<key>`), the same one Lucia and `openStorage()` use; items saved under the old `lucia:lucia_state.json:` prefix are moved over. Other file names are registered like flutter_lucia's `FileStorage`, so clearing the default storage there leaves them alone.
- README: the "Part of Lucia" table lists `lucia_prime`, the one-dependency option.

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
