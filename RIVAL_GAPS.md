<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="doc/assets/lucia-mask-tricolor-dark.png">
    <img src="doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Where rivals were still ahead of Lucia (2026-12-19)

A second pass after `FEATURE_PARITY.md` (139 rows, all Have or By design) and `ROUTER_PARITY.md`
(66 rows): capabilities those tables did not list, checked against Lucia's code, not assumed.

**Rivals**: GetX; bloc / flutter_bloc / hydrated_bloc / replay_bloc / bloc_concurrency / bloc_test;
riverpod / riverpod_generator / riverpod_lint / hooks_riverpod; provider; mobx / mobx_codegen;
signals / solidart / state_beacon; redux; go_router / auto_route / beamer; http / dio / chopper /
retrofit; and TanStack Query (the reference for server-state caching that Riverpod users ask for).

**Verdicts**: **Fixed** = was missing, added today (file + test). **Had** = Lucia already had it
(evidence). **Partial** = possible, more code than the rival. **Left** = not done, reason given.
**By design** = deliberately not copied.

## Summary

| Verdict | Rows |
|---|---|
| Fixed today | 22 |
| Had already | 13 |
| Partial | 1 |
| Left | 3 |
| By design | 4 |
| **Total** | **43** |

## A. Server data (TanStack Query, Riverpod families, signals `computedAsync`)

| # | Capability | Rival | Lucia before | Verdict | Evidence now |
|---|---|---|---|---|---|
| 1 | Data cached per key, shared by every screen | TanStack `useQuery`, RP `FutureProvider.family` | `StoreRef.family` + `AsyncStore`, hand-written | **Fixed** | `CachedQuery<K, T>` (`packages/lucia/lib/src/data/query.dart`); test `lucia/test/data_test.dart` "first use fetches..." |
| 2 | One request for many readers (in-flight dedupe) | TanStack, RP (one provider instance) | none at cache level | **Fixed** | `QueryCell._start` shares `_inFlight`; same test |
| 3 | Stale time; refetch stale data when a screen starts showing it | TanStack `staleTime`, `refetchOnMount` | none | **Fixed** | `staleAfter`, `QueryCell.onActive`; tests "fresh data is not fetched again", "a new follower refetches" |
| 4 | Refetch when the app returns to the foreground | TanStack `refetchOnWindowFocus` | none | **Fixed** | `CachedQuery.refetchStale()`, `RefetchOnResume` (`flutter_lucia/lib/src/refetch.dart`); test `flutter_lucia/test/data_widgets_test.dart` |
| 5 | Refetch when the network comes back | TanStack `refetchOnReconnect` | none | **Fixed** | `RefetchOnResume(online:)`; same test |
| 6 | Polling while visible | TanStack `refetchInterval`, RP (timer + `invalidateSelf`) | `Timer` by hand | **Fixed** | `refetchEvery` (runs only while followed); test "refetchEvery polls only while followed" |
| 7 | Invalidate by key / predicate | TanStack `invalidateQueries`, RP `ref.invalidate(family)` | `StoreRef.reset` per key | **Fixed** | `invalidate([where])`; test "invalidate refetches followed keys..." |
| 8 | Prefetch before a screen opens | TanStack `prefetchQuery` | none | **Fixed** | `prefetch(key)`, `fetch(key)` |
| 9 | Write into the cache without fetching | TanStack `setQueryData` | none | **Fixed** | `setData`, `updateAll`; tests "setData and updateAll", "setData cancels a running fetch" |
| 10 | Garbage-collect unused cache entries after a while | TanStack `gcTime`, RP `keepAlive` + timer | `keepFor` on `StoreRef` only | **Fixed** | `keepFor` per query; test "unfollowed cells are removed after keepFor" |
| 11 | Optimistic change of cached data with rollback | TanStack `onMutate` + rollback | none | **Fixed** | `QueryCell.optimistic`; tests "optimistic ..." |
| 12 | Optimistic mutation with rollback | RP mutations docs, TanStack | `Mutation` without rollback | **Fixed** | `Mutation.runOptimistic` (`lib/src/data/optimistic.dart`); tests "Mutation.runOptimistic" |
| 13 | Infinite list: pages, load more, end, retry a page, refresh | TanStack `useInfiniteQuery`, `infinite_scroll_pagination` (used with every library) | cookbook recipe (~40 lines) | **Fixed** | `PagedCell<C, T>` + `PageResult` (`lib/src/data/paged.dart`); 5 unit tests + ListView widget test |
| 14 | Offline write queue that survives restarts, retries with backoff | TanStack paused mutations + persister; none in BLoC/RP/GetX | none | **Fixed** | `SyncQueue` + `SyncJob` (`lib/src/data/sync_queue.dart`); 8 tests |
| 15 | Async data that re-fetches when its input changes | RP `ref.watch` in `FutureProvider`, signals `computedAsync` | Had | Had | `AsyncDerived` (`core/async_extras.dart`) |
| 16 | Keep data while refreshing, retry with backoff, pause when hidden | RP 3 | Had | Had | FEATURE_PARITY rows 34, 42, 53 |
| 17 | Cache inspector in DevTools | TanStack Query Devtools | cells show as ordinary stores labelled `CachedQuery[key]` | **Left** | needs a DevTools panel; owned by the observability agent today. Stores already appear with state, so the gap is a dedicated view, not data |

## B. Network (http, dio, chopper, retrofit)

| # | Capability | Rival | Lucia | Verdict | Evidence |
|---|---|---|---|---|---|
| 18 | One token refresh for many 401s | dio `QueuedInterceptor` | Had | Had | `AuthInterceptor._refreshing` (`lucia_net/lib/src/net.dart`) |
| 19 | Cancel tokens | dio `CancelToken` | Had | Had | `CancelToken` (`net.dart`) |
| 20 | Mock transport for tests | http `MockClient`, dio adapters | Had | Had | `FakeTransport` (`lucia_net/lib/testing.dart`) |
| 21 | Multipart / form data | dio `FormData` | Had | Had | `FormFile`, `multipart_test.dart` |
| 22 | Serve stale cache when offline | dio_cache_interceptor | Had | Had | `Net(staleWhenOffline:)` |
| 23 | WebSocket with reconnect | GetX `GetSocket`, web_socket_channel + code | Had | Had | `Net.socket` (`socket.dart`) |
| 24 | Two identical GETs in flight share one request (at the HTTP layer) | dio_cache_interceptor (partly), TanStack (at cache level) | none in `Net` | **Left** | `CachedQuery` dedupes per key (row 2), which is where apps need it; changing `Net` belongs to the network-speed agent working in `lucia_net` today |
| 25 | Typed API client from annotations | retrofit, chopper | `Net.get<T>(fromJson:)` | By design | code generation is excluded (FEATURE_PARITY row 113) |

## C. Forms

| # | Capability | Rival | Lucia before | Verdict | Evidence now |
|---|---|---|---|---|---|
| 26 | Show a server error on a field ("email taken") | Flutter `forceErrorText`, reactive_forms `setErrors`, formz | only `validate` output | **Fixed** | `TextCell.showError` (`flutter_lucia/lib/src/text_cell.dart`); 2 tests in `data_widgets_test.dart` |
| 27 | "Unsaved changes?": form dirty state, mark as saved | reactive_forms `dirty`, flutter_form_builder | none | **Fixed** | `FormCells.isDirty`, `markSaved()` (`forms.dart`); test "isDirty follows edits" |
| 28 | Async validator with debounce (username check while typing) | reactive_forms `asyncValidators` | `debounced` + `showError`, by hand | Partial | a `TextCell` listener with `debounced(...)` calling `showError` is ~6 lines; not worth a second validator API |

## D. Tooling and docs

| # | Capability | Rival | Lucia before | Verdict | Evidence now |
|---|---|---|---|---|---|
| 29 | Editor assist "wrap with builder" without a warning | bloc VS Code ext "Wrap with BlocBuilder", riverpod_lint "Wrap with Consumer" | only as the fix of `lucia_read_outside_watch` | **Fixed** | `WrapWithWatch` assist (`lucia_lint/lib/src/assists.dart`, registered in `main.dart`); `lucia_lint/test/assists_test.dart` |
| 30 | "Convert to ConsumerWidget"-style assist | riverpod_lint, hooks_riverpod | none | **Fixed** | `ConvertToWatchWidget` assist; same test file |
| 31 | VS Code snippets | bloc ext, "Flutter Riverpod Snippets" ext, GetX snippets ext | none | **Fixed** | `tools/vscode/lucia.code-snippets` (8 snippets), guide section 12 |
| 32 | Migration guide from GetX | (BLoC had one) | none | **Fixed** | `doc/migrate_from_getx.md`, compiled by `docs_test` |
| 33 | Migration guide from Riverpod | | none | **Fixed** | `doc/migrate_from_riverpod.md` (includes a passing override test) |
| 34 | Migration guides from Provider and MobX | | none | **Fixed** | `doc/migrate_from_provider.md`, `doc/migrate_from_mobx.md` |
| 35 | Migration guide from BLoC | | Had | Had | `doc/migrating-from-bloc.md` (kept under its old name: README and SPEC link to it) |
| 36 | Lint count | riverpod_lint ~30 rules | 14 rules, 4 fixes, now 2 assists | Had | most riverpod_lint rules police `ref` and code generation, which Lucia does not have |
| 37 | Code generation conveniences | riverpod_generator, mobx_codegen, freezed-style unions | none | By design | no build_runner step is a Lucia goal |

## E. Other areas checked

| # | Capability | Rival | Lucia | Verdict | Evidence / reason |
|---|---|---|---|---|---|
| 38 | Heavy work off the UI isolate | none of the rivals has a state-level API (Flutter `compute`) | `load(() => Isolate.run(...))` | Had | SDK call works inside any store method on native; web has no isolates for any library |
| 39 | Hot reload, restoration, time travel, undo | MobX, BLoC, Redux devtools, replay_bloc | Had | Had | FEATURE_PARITY rows 87, 88, 100, 107 |
| 40 | Plural / placeholder translations | GetX `trPlural`, `trParams` | Had | Had | `Translations.plural`, `call(key, args)` (`core/translations.dart`) |
| 41 | Buffered / filtered / timestamped values | state_beacon `Beacon.bufferedCount`, `filtered`, `timestamped` | `Derived`, `listen`, `ListCell` | **Left** | niche (no other rival has them); 3 lines with `listen` + `ListCell`; a new type each would add API surface for little use |
| 42 | Redux reducers / event classes / single global store | redux, bloc | By design | By design | FEATURE_PARITY rows 13, 14, 139 |
| 43 | Infinite-list widget with built-in first-page / new-page indicators | infinite_scroll_pagination `PagedListView` | `PagedCell` state + `loadMoreNear` in any `ListView` | By design | a widget would pick Material visuals; the state carries every flag the end-of-list row needs |

## Cost to apps that do not use them

All new runtime code is in separate libraries (`packages/lucia/lib/src/data/*.dart`,
`flutter_lucia/lib/src/refetch.dart`) exported from `lucia.dart` / `flutter_lucia.dart`; nothing is
registered at start-up. `CachedQuery._live` is a lazily initialised static, made by the first
`CachedQuery`. `TextCell.showError` and `FormCells.isDirty` create their cells on first use. An app
that references none of these types compiles none of them in (tree shaking). The new type names are
listed in `naming.dart` `_luciaNames` so web stack frames skip them like other Lucia frames.

`CachedQuery` is not called `Query` because `cloud_firestore` exports a `Query` class: a Lucia upgrade
must not make existing Firestore code ambiguous.
