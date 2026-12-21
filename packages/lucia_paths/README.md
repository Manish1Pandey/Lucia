# lucia_paths

The app's own data and cache folders on Android, iOS, macOS, Linux and
Windows, for [Lucia](https://pub.dev/packages/lucia). The platform code is
Lucia's own (Kotlin, Swift and Dart): the only dependencies are the Flutter
SDK and `lucia`.

## Install

```sh
flutter pub add lucia lucia_paths
```

## Quick start

Saved state (`Persist`, `PersistedCell`) needs no setup and no extra
package: Lucia opens a file in this same folder by itself. Use this
package when you want the folder paths for your own files, or the cache
folder. Setting `Lucia.storage` as below is optional, and must happen
before anything saved is read.

```dart
import 'package:flutter/widgets.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_paths/lucia_paths.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Lucia.storage = await fileStorageInAppData();
  runApp(const Directionality(
    textDirection: TextDirection.ltr,
    child: Text('Stores with Persist now save to the app data folder.'),
  ));
}
```

Every store with `Persist` now saves to `lucia_state.json` in the app data
folder and restores from it on the next start. A complete app that counts
its opens is in [example/main.dart](example/main.dart). The guide is
[doc/start.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/start.md).

## API

| Function | Returns |
| --- | --- |
| `appDataDirectory()` | Folder for files the app must keep (settings, saved state, databases). Private to the app; not cleared by the system. |
| `cacheDirectory()` | Folder for files the app can rebuild. The system may clear it when space runs low. |
| `fileStorageInAppData({fileName})` | Lucia's `FileStorage`, opened in `appDataDirectory()`. |
| `storageInAppData({fileName})` | The storage that works on this platform: `FileStorage` in `appDataDirectory()`, or browser `localStorage` (`WebStorage`) on the web. |

Both folders are created if missing and are the same on every call.

| Platform | `appDataDirectory()` | `cacheDirectory()` | Code |
| --- | --- | --- | --- |
| Android | `Context.getFilesDir()` | `Context.getCacheDir()` | Kotlin |
| iOS | `Library/Application Support` | `Library/Caches` | Swift |
| macOS, App Sandbox | `~/Library/Containers/<id>/Data/Library/Application Support` | `.../Library/Caches` | Swift |
| macOS, no sandbox | `~/Library/Application Support/<bundle id>` | `~/Library/Caches/<bundle id>` | Swift |
| Linux | `$XDG_DATA_HOME/<app id>` or `~/.local/share/<app id>` | `$XDG_CACHE_HOME/<app id>` or `~/.cache/<app id>` | Dart |
| Windows | `%APPDATA%\<app>` | `%LOCALAPPDATA%\<app>` | Dart |
| Web | throws `UnsupportedError` | throws `UnsupportedError` | |

- **Linux** `<app id>` is the GTK application id (`APPLICATION_ID` in
  `linux/CMakeLists.txt`), or the executable name when there is none.
- **Windows** `<app>` is the executable name without `.exe`
  (`BINARY_NAME` in `windows/CMakeLists.txt`).
- **Web** has no folders: `storageInAppData()` gives Lucia's `WebStorage`
  (`localStorage`) there, or set `Lucia.storage = WebStorage()` or
  `IndexedDbStorage` yourself.

## Errors

- `LuciaPathsException`: the platform could not give or create the folder.
  Its `cause` holds the platform error. Right after adding the package, a
  running app has no native plugin yet: stop it and run again (hot restart
  does not load new plugins); the message says so.
- `UnsupportedError`: web and Fuchsia.

## Tests

In unit tests there is no native plugin. Either set a folder yourself:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_paths/lucia_paths.dart';

void main() {
  setUp(() {
    LuciaPathsPlatform.instance = LuciaPathsLinux(
      environment: {'XDG_DATA_HOME': Directory.systemTemp.path},
      applicationId: 'test_app',
    );
  });

  test('the data folder is under XDG_DATA_HOME', () async {
    final dir = await appDataDirectory();
    expect(dir.path, endsWith('test_app'));
  });
}
```

or answer the `MethodChannelLuciaPaths.channel` with
`TestDefaultBinaryMessengerBinding`. For stores with `Persist`, tests
need no folder at all: while `Lucia.storage` is not set, each test gets
its own in-memory storage by itself.
