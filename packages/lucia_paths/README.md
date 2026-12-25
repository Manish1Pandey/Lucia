<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_paths-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_paths-light.png" alt="Lucia" width="220">
  </picture>
</p>

<h1 align="center">lucia_paths</h1>

<p align="center">
  <b>The app's own folders, on every system.</b><br>
  Data and cache folders on Android, iOS, macOS, Linux and Windows.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.8.2-2F6868" alt="version 0.8.2"> <img src="https://img.shields.io/badge/third--party%20dependencies-0-2F6868" alt="0 third-party dependencies"> <img src="https://img.shields.io/badge/tests-34%20passing-2F6868" alt="34 tests passing"> <img src="https://img.shields.io/badge/license-MIT-2F6868" alt="MIT license">
</p>

---

**Contents**

- [About](#about)
- [Install](#install)
- [Quick start](#quick-start)
- [API](#api)
- [Errors](#errors)
- [Tests](#tests)
- [Part of Lucia](#part-of-lucia)

## About

- **DATA AND CACHE.** The right folder for files the app keeps, and for files it can lose.
- **EVERY SYSTEM.** Android, iOS, macOS, Linux and Windows.
- **ITS OWN PLATFORM CODE.** Kotlin, Swift and Dart written for Lucia.
- **NOTHING ELSE.** Only the Flutter SDK and `lucia`.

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

## Part of Lucia

`lucia_paths` is one package of [Lucia](https://github.com/Manish1Pandey/Lucia),
state management for Flutter with its own routing, networking and gRPC,
and no third-party dependencies.

| Package | What |
|---|---|
| [`lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia) | The core, pure Dart. |
| [`flutter_lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/flutter_lucia) | Widgets for Flutter. Includes `lucia`. |
| [`lucia_router`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_router) | Typed routes, deep links, guards. |
| [`lucia_net`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_net) | HTTP client: typed data, retries, cache, cancel. |
| [`lucia_grpc`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_grpc) | gRPC client with its own HTTP/2, and gRPC-Web. |
| [`lucia_test`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_test) | Store test helpers (now in `flutter_lucia`). |
| [`lucia_lint`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_lint) | Editor warnings and quick fixes. |
| [`lucia_prime`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_prime) | All of Lucia in one dependency. |
