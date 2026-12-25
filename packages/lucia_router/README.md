<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_router-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_router-light.png" alt="Lucia" width="220">
  </picture>
</p>

<h1 align="center">lucia_router</h1>

<p align="center">
  <b>The router for Lucia.</b><br>
  Typed screens, navigation from anywhere, guards that follow your stores.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.8.0-2F6868" alt="version 0.8.0"> <img src="https://img.shields.io/badge/third--party%20dependencies-0-2F6868" alt="0 third-party dependencies"> <img src="https://img.shields.io/badge/tests-149%20passing-2F6868" alt="149 tests passing"> <img src="https://img.shields.io/badge/license-MIT-2F6868" alt="MIT license">
</p>

---

**Contents**

- [About](#about)
- [Install](#install)
- [Quick start](#quick-start)
- [What it does](#what-it-does)
- [How it compares](#how-it-compares)
- [Heroes in tabs and shells](#heroes-in-tabs-and-shells)
- [Part of Lucia](#part-of-lucia)

## About

- **TYPED SCREENS.** Routes carry typed parameters; a wrong type does not compile.
- **NAVIGATE FROM ANYWHERE.** No `BuildContext` needed to move between screens.
- **GUARDS FOLLOW STORES.** "Signed in?" reads a store, and runs again by itself when it changes.
- **NO CODE GENERATION.** Plain Dart, nothing to run before you build.

lucia_router is the optional router for [Lucia](https://pub.dev/packages/lucia):
typed screens, navigation from anywhere and guards that follow your stores,
with no code generation and no `BuildContext` needed to move between screens.

## Install

```sh
flutter pub add lucia_router flutter_lucia lucia
```

## Quick start

```dart
import 'package:flutter/widgets.dart';
import 'package:lucia_router/lucia_router.dart';

final home = Screen('/', () => const Text('Home'));
final about = Screen('/about', () => const Text('About'));
final nav = Nav(screens: [home, about]);

void main() => runApp(WidgetsApp.router(
      color: const Color(0xFF6750A4),
      routerConfig: nav,
    ));
```

Open `/about` in the browser, or call `nav.go(about)` from anywhere. The
guide is [doc/start.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/start.md); the routing guide is
[doc/routing.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/routing.md). A small shop with a sign-in guard, a
checkout flow and tabs is in [example/](example/).

## What it does

- typed screens and typed query parameters, without code generation, with one canonical URL per screen;
- navigation from anywhere, without a `BuildContext`;
- results from every pushed screen, dialog and sheet;
- guards that re-run by themselves when your stores change, redirect by screen or URL, and return to the deep link after sign-in on their own;
- leave guards that work with back gestures, browser back and `go`;
- stores that belong to a screen;
- tabs that keep their state, in an `IndexedStack` or any container, with tab roots that take parameters;
- the whole stack, pushed screens included, in browser history and in restoration;
- platform page transitions with the iOS edge swipe and Android predictive back gestures, plus GetX's transition names; every transition is painted by one render object, so no widget rebuilds while it runs;
- observers (`RouteAware`, Sentry, Firebase), the root navigator key, and your own key for each shell and tab navigator;
- guard priorities and page lifecycle callbacks (`onEnter`, `onBuilt`, `onLeave`, `onDispose`);
- screens that open over the tab bar (`root: true`), `backUntil`, `pushAndClear`, `remove`, navigation by name, and `preventDuplicates`;
- an error handler and error page, `extra` that survives a refresh (`extraCodec`), `*rest` paths, case and trailing-slash options, `#fragment`s, and `context.navState`;
- your own `Page` classes (`pageBuilder`), see-through pages (`opaque`, `barrierColor`), and dialog and sheet queries (`isDialogOpen`, `closeOverlays`);
- no dependencies outside the Flutter SDK: it is built on `package:flutter/widgets.dart` and works with any UI kit.

## How it compares

| | go_router 18 | GetX 4.7 | lucia_router |
|---|---|---|---|
| Typed path parameters | with code generation | no | yes, no code generation |
| Navigate without `BuildContext` | through the router object | yes | yes |
| Result from `push`, dialog, sheet | `push` | yes | yes |
| Typed query parameters | with code generation | no | `Query<int>('page')` |
| Guards re-run when state changes | through `refreshListenable` | no | yes, by themselves |
| Back to the deep link after sign-in | the login page calls `go(from)` | by hand | by itself (`to.detour`) |
| Leave guard | `onExit` | back only (`PopScope`) | `leave:` / `LeaveGuard` |
| Custom tab container | `navigatorContainerBuilder` | by hand | `Tabs(container:)` |
| Stores that belong to a screen | no | `Bindings` | `stores:` |
| Tabs that keep their state | `StatefulShellRoute` + branches | by hand | `Tabs` |
| Pushed screens after browser back, forward and refresh | its docs warn about it | no web history documented | the whole stack comes back |
| Restoration | `restorationId` per shell and page | no | one `restorationScopeId` |
| Dialogs, sheets, snack bars without context | no | yes | yes |
| Navigator observers, root navigator key | yes | yes | yes |
| Key for each shell and tab navigator | `navigatorKey` (a reused key is an error while the old shell animates out) | `Get.nestedKey(id)` | `navigatorKey`, `navigatorKeys`; a key is never in the tree twice |
| Guard order, page lifecycle callbacks | fixed order; `onExit` | `priority`, `onPageCalled`, `onPageBuilt`, `onPageDispose` | `guardPriority`, `onEnter`, `onBuilt`, `onLeave`, `onDispose` |
| Push over the tab bar | `parentNavigatorKey` | no | `root: true` |
| `extra` after a refresh | `extraCodec` | no | `extraCodec` |
| Back until, push and clear, remove any | no | yes | yes |
| Error handler | `onException` | no | `onError` |
| Widget rebuilds per transition frame | yes | yes | none |

A typical routing task is a sign-in guard, a typed screen with a result, and two tabs. Lucia takes 53 lines and 15 library names to learn, go_router 70 lines and 16 names, and GetX 68 lines and 17 names.

Full guide: [doc/routing.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/routing.md). Example app: [example/](example/).

## Heroes in tabs and shells

`Hero` widgets fly between the screens of a tab or a shell by default: each
navigator that `Tabs` and `Shell` make has its own hero controller. On every
push and pop that controller checks the page being left for heroes. An app
with no `Hero` in its tabs can turn this off:

```dart
import 'package:flutter/widgets.dart';
import 'package:lucia_router/lucia_router.dart';

final feed = Screen('/feed', () => const Text('Feed'));
final me = Screen('/me', () => const Text('Me'));
final inbox = Screen('/inbox', () => const Text('Inbox'));

final nav = Nav(
  initial: '/feed',
  screens: [
    Tabs(
      tabs: [feed, me],
      builder: (context, tabs) => tabs.view,
      heroes: false,
    ),
    Shell(
      builder: (context, child) => child,
      children: [inbox],
      heroes: false,
    ),
  ],
);
```

With `heroes: false` those navigators get no hero controller, like a plain
nested `Navigator` (GetX's nested navigators have none either): no hero flies
inside them, no push or pop looks for heroes, and a pushed page is on screen
from its first frame (with a hero controller it is offstage for that frame,
as in Flutter). Push, pop, results, deep links, tab switches and restoration
are the same either way. Leaving it out changes nothing.

The root navigator, which holds `Tabs`, `Shell` and `root: true` screens, is
not affected: it uses the hero controller of the app widget, as Flutter
does (`MaterialApp` and `CupertinoApp` give one, `WidgetsApp` none).

## Part of Lucia

`lucia_router` is one package of [Lucia](https://github.com/Manish1Pandey/Lucia),
state management for Flutter with its own routing, networking and gRPC,
and no third-party dependencies.

| Package | What |
|---|---|
| [`lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia) | The core, pure Dart. |
| [`flutter_lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/flutter_lucia) | Widgets for Flutter. Includes `lucia`. |
| [`lucia_net`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_net) | HTTP client: typed data, retries, cache, cancel. |
| [`lucia_grpc`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_grpc) | gRPC client with its own HTTP/2, and gRPC-Web. |
| [`lucia_paths`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_paths) | Folders to save files in, on each system. |
| [`lucia_test`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_test) | Store test helpers (now in `flutter_lucia`). |
| [`lucia_lint`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_lint) | Editor warnings and quick fixes. |
| [`lucia_prime`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_prime) | All of Lucia in one dependency. |
