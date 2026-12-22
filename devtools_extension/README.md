<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Lucia DevTools panel

The **Lucia** tab in Dart DevTools (FR-33). It shows, for the app DevTools is
connected to:

- **Stores**: every live Lucia store, its type and its current state,
  including stores the app made before DevTools connected. When two live
  stores share a type (two `Cell<int>`s) each name gets the store's id, so
  they can be told apart. A store's `label` (`Cell(0, label: 'count')`,
  `super(0, label: 'cart')`, `ListCell<int>()..label = 'ids'`), when it has
  one, is shown instead.
- **Changes**: the change timeline (store, method, previous -> next state,
  time). Press **Record changes** to start it; older changes beyond the log's
  limit are counted as dropped.
- **Time travel**: click a change, or drag the slider (arrow keys work too), and
  the app shows the state as it was then, paused. **Back to live** resumes.
- **Queries** tab: every live `CachedQuery` with its options (stale time,
  how long unused keys are kept, polling), and each cached key with its status
  (fresh, stale, fetching, error), data age, listener count, last fetch time,
  data and error. **Refetch**, **Invalidate** and **Remove** act on one key
  (or, from the query's line, on all its keys); **Refetch stale** does what an
  app resume does.
- **Sync queue** tab: every live `SyncQueue`, online or offline, sending or
  waiting to retry, with its waiting jobs (the next one on top) and the jobs
  that gave up; **Send now**, **Retry failed**, **Discard failed**.

Click a store, key or job to see all of it. A filter box above the lists
narrows the current tab (stores and changes; queries, keys, status and data;
jobs). Keys: `/` or Ctrl/Cmd+F filters, Esc clears the filter, Alt+1/2/3 picks a
tab, the up and down arrows move between rows, Enter opens a row; on a query
key, R refetches, I invalidates and Delete removes. Errors show in a bar that
can be copied and dismissed.

The panel follows DevTools' light or dark theme (and an IDE's background color
when DevTools is embedded in an IDE). It refreshes by itself when the app
changes, reconnects after a hot restart, and retries when the connection drops.

## Open it

1. Run an app that depends on `lucia` (directly or through `flutter_lucia`)
   in debug or profile mode: `flutter run`.
2. Open DevTools from the link `flutter run` prints, or from your IDE.
3. The first time, DevTools asks whether to enable the `lucia` extension: allow
   it. The **Lucia** tab then appears in the DevTools tab bar.

Lucia registers its service extensions (`ext.lucia.log`, `enable`, `jumpTo`,
`resume`, `track`) when the app creates its first store, and never in release
builds. Until then the panel says Lucia is not running in the app yet.
The first `CachedQuery` registers `ext.lucia.queries` and `queryAction`, and
the first `SyncQueue` registers `ext.lucia.syncQueues` and `syncAction`
(debug and profile builds only; a release build carries none of it). An app
that makes neither registers and keeps nothing for them. Once the panel has
asked for them, their changes arrive as `lucia:queries` / `lucia:sync` events.

### How stores are found

The app keeps no list of its stores: a store costs no memory for DevTools,
whether DevTools is open or not. The panel finds the stores on the app's
heap through the VM service instead:

1. `getIsolate`, then `getObject` on `package:lucia/src/core.dart`, finds
   Lucia's store base class `_StoreCore` (once per isolate).
2. `getInstancesAsList` lists its live instances, subclasses included.
3. `invoke` of the class's static `devToolsStores` on that list returns the
   stores JSON (`id`, `type`, `state`, `label`), read by `package:lucia` in
   the app; a long reply is fetched in full with `getObject`.

The VM service of a web app (DWDS) cannot list instances. There the panel
calls `ext.lucia.track`: from that call on, and only then, Lucia keeps weak
references to the stores the app makes, so the panel lists the stores made
since it connected, and says so above the list.

## How it is built

Only the Flutter SDK is used, with no pub packages:

| Part | Files | What it does |
| --- | --- | --- |
| DevTools host protocol | `lib/src/host/` | The `postMessage` events DevTools and an extension iframe exchange: `vmServiceConnection`, `themeUpdate`, `ping`/`pong`, `forceReload` in; `showNotification`, `showBannerMessage`, `copyToClipboard` out. Same message formats and origin checks as DevTools' own extension framework. Browser access through `dart:js_interop`. |
| VM service client | `lib/src/vm/` | JSON-RPC 2.0 over a browser WebSocket (or SSE for Dart web apps served by DWDS): `getVersion`, `getVM`, `getIsolate`, `streamListen` (`Isolate`, `Extension`), service extension calls on the main isolate, the store list from the heap (`store_finder.dart`: `getObject`, `getInstancesAsList`, `invoke`), error and sentinel mapping, main isolate tracking across hot restarts. |
| Connection | `lib/src/service_connection.dart` | Connects to the URI DevTools passes in, reconnects with back-off, turns `lucia:changed`, `lucia:queries` and `lucia:sync` events into panel refreshes. |
| UI | `lib/src/panel.dart`, `lib/src/queries_view.dart`, `lib/src/sync_view.dart`, `lib/src/ui/` | Built with `package:flutter/widgets.dart` only: DevTools' color palettes, drawn icons (no icon font), its own slider, tabs, filter box, status chips, hints and progress line. |

## Develop

```sh
cd devtools_extension
flutter analyze
flutter test
```

The tests cover the panel (with a fake app), the JSON-RPC client, the VM client
(isolate discovery, hot restart, events, errors), the host handshake, the
connection's reconnects, an end-to-end run of the whole app against a fake VM
service, and the `config.yaml` rules DevTools applies.

## Rebuild the extension

The built web app lives in `packages/lucia/extension/devtools/build`, next to
`config.yaml`. DevTools loads it from there. To rebuild:

```sh
cd devtools_extension
flutter build web --release --no-tree-shake-icons
chmod 0755 build/web/canvaskit/canvaskit.js build/web/canvaskit/canvaskit.wasm
rm -rf ../packages/lucia/extension/devtools/build
cp -R build/web ../packages/lucia/extension/devtools/build
```

When the `lucia` package version changes, change `version` in
`packages/lucia/extension/devtools/config.yaml` and in this package's
`pubspec.yaml` to match (a test checks this).
