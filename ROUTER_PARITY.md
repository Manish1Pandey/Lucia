<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="doc/assets/lucia-mask-tricolor-dark.png">
    <img src="doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# lucia_router parity audit

Audited 2026-12-19, read-only. Sources: `packages/lucia_router` (lib, tests, README), `doc/routing.md`, `SPEC.md` FR-54..69, go_router 18.2.1 and get 4.7.3 from `~/.pub-cache` (the versions in `lucia-router-comparison/pubspec.lock`), and Flutter's Navigator 2.0 API. No pub.dev pages were fetched; go_router and GetX behaviour was checked against the local package sources.

Updated 2026-12-19 after the parity work: statuses below cite the tests that prove them.

Status: **Y** = lucia_router has it, **P** = partial, **M** = missing. "T:" cites a test group, "API:" the Lucia symbol. Items marked (unverified) were not found in the source and not confirmed by a test; treat them as M until someone runs a probe.

## 1. Feature table

### go_router

| # | Feature | Status | Lucia evidence | Ergonomics (go_router vs Lucia) |
|---|---|---|---|---|
| G1 | Nested sub-routes, relative paths | Y | `Screen(children:)`, `T: typed destinations, parent stack` | same size |
| G2 | Path parameters | Y, typed | `Screen1<int>('/u/:id', ...)` | go_router: `int.parse(state.pathParameters['id']!)` or codegen; Lucia: 0 extra lines |
| G3 | Query parameters | Y, typed | `Query<int>('page')`, `context.param`, `T: typed, validated, with defaults` | go_router: string map or codegen |
| G4 | Wildcard / splat / regex path segment | Y | `Screen1<String>('/files/*path', ...)`, T(parity_test): "a *rest segment takes the rest of the path" | go_router `/files/*rest`; Lucia same length, typed |
| G5 | Case sensitivity, trailing slash options | Y | `Nav(caseSensitive:, trailingSlash:)`; lenient matches show the canonical URL. Probe: trailing slash already matched before, but the URL kept the slash; case was already sensitive. T(parity_test): "case and trailing slashes: lenient by option, one URL" | same |
| G6 | Named routes (`goNamed(name, pathParameters:)`) | Y | `nav.goNamed / pushNamed / named(name, params:)`, T(parity_test): "goNamed and pushNamed find a screen by name" | same; typed `user(42)` still recommended |
| G7 | Type-safe routes (go_router_builder) | Y, no codegen | `Screen1/2/3`, README table | go_router: ~12 lines + build_runner per route; Lucia 1 line |
| G8 | `ShellRoute` | Y | `Shell(builder:, children:)` | same |
| G9 | `StatefulShellRoute.indexedStack`, branches | Y | `Tabs`, `T: a PageView container keeps every tab and restores` | Lucia ~10 fewer lines |
| G10 | `navigatorContainerBuilder` | Y | `Tabs(container:)` | same |
| G11 | `goBranch(i, initialLocation:)` | Y | `TabsView.select(i, [to])`, `backToFirst` | same |
| G12 | `parentNavigatorKey` (push a screen over the shell, hiding the tab bar) | Y | `Screen(root: true)`, T(parity_test): "a push covers the tab bar; back shows it again", "a link opens it over its parents, which stay in the tab" | go_router: 1 argument + a key; Lucia: 1 argument |
| G13 | Per-branch `observers`, `restorationScopeId`, navigator key | Y | `Tabs(observers: (tab) => [...], navigatorKeys: [...])`, `Shell(observers: () => [...], navigatorKey: key)`; one `restorationScopeId` for the app by design (FR-65), T(parity_test): "each tab and shell navigator has its own observers" | |
| G14 | Top-level `redirect` | Y | `Nav(guard:)` | same |
| G15 | Per-route `redirect` | Y | `Screen(guard:)` | same |
| G16 | `refreshListenable` | Y, automatic | guards re-run when stores they read change; `T: signing in returns to the deep link by itself` | go_router: `refreshListenable` + stream adapter; Lucia 0 lines |
| G17 | Redirect loop limit | Y | `Nav.redirectLimit` = 10 | |
| G18 | `onEnter` (block or redirect) | Y | guard returning `Nav.stay` | |
| G19 | `onExit` | Y, wider | `Screen(leave:)`, `LeaveGuard`, `T: a screen can refuse back, go, backTo and browser back` | |
| G20 | `errorBuilder` / `errorPageBuilder` | Y | `Nav(errorPage: (uri, error) => ...)`, `NavState.error`, T(parity_test): "errorPage shows the error; onError may decline" | |
| G21 | `onException` (global handler, can redirect or swallow) | Y | `Nav(onError: (error, uri) => Destination?)`, T(parity_test): "onError redirects a failed navigation" | same size |
| G22 | Per-route `pageBuilder`, `CustomTransitionPage`, page key | Y | `pageBuilder: (state, child) => Page` with `state.pageKey`, plus `opaque`, `maintainState`, `barrierColor`, `barrierDismissible`; T(parity_test): "pageBuilder builds the page; results still arrive", "pageBuilder must use the page key", "a see-through page keeps the page below visible" | |
| G23 | `NoTransitionPage` | Y | `ScreenTransition.none` | |
| G24 | Deep linking | Y | `Nav` is a `RouterConfig`; `_Provider.didPushRouteInformation`; platform manifest setup is Flutter's, same as go_router | |
| G25 | Web URL strategy (path vs hash) | Y | same as go_router: the app calls Flutter's `usePathUrlStrategy()`; Lucia adds nothing to it | parity |
| G26 | URL reflects imperative `push` | Y, better | whole stack in history entry, `T: browser back keeps the screens that stay`, `tool/browser_check.mjs` | go_router: `optionURLReflectsImperativeAPIs` flag and a warning in its docs |
| G27 | State restoration | Y, simpler | one `restorationScopeId`, FR-65 | go_router: `restorationId` per shell and page |
| G28 | `extra` | Y | `extra:` + `context.extra<T>()`; survives refresh with `extraCodec` | |
| G29 | `extraCodec` (extra survives refresh) | Y | `Nav(extraCodec: Codec<Object?, Object?>)`, T(parity_test): "extraCodec keeps extra through history and refresh", "without a codec, extra is gone after a refresh" | same |
| G30 | `initialExtra` | Y | `Nav(initialExtra:)`, T(parity_test): "initialExtra reaches the first screen" | same |
| G31 | `observers` (NavigatorObserver list) | Y | `Nav(observers: [...])`, T(parity_test): "observers hear the root navigator; RouteAware works" | same |
| G32 | `navigatorKey` (root navigator for third-party code) | Y | `nav.navigatorKey`, `Nav(navigatorKey:)`, T(parity_test): "a key without observers still reaches the navigator" | same |
| G33 | `pop(result)` | Y | `nav.back(result)` | |
| G34 | `canPop` | Y | `nav.canBack` | |
| G35 | `pushReplacement` / `replace` | Y | `nav.replace<T>` | |
| G36 | `refresh()` (re-run redirects now) | Y | `nav.refresh()`, T(parity_test): "refresh re-runs guards that read plain values" | same |
| G37 | URL fragment (`#section`) | Y | `dest.withFragment()`, `goUrl('/x#y')`, `NavState.fragment`, kept in history; T(parity_test): "context.navState; a #fragment stays through history" | `fragment:` on goNamed |
| G38 | `GoRouterState` (fullPath, matchedLocation, uri, pageKey, name) | Y | `context.navState` / `nav.state`: uri, path, name, args, query, fragment, extra, error, pageKey; same test as G37 | |
| G39 | Dynamic routing config | Y | `nav.screens = [...]`, FR-67 | |
| G40 | `debugLogDiagnostics` | Y | `Nav(debugRedirects: true)` logs each chain in debug builds, T(parity_test): "logs each guard chain" | |
| G41 | `initialLocation` | Y | `Nav(initial:)` | |
| G42 | Nested `Navigator` per `Shell` addressable by key | Y | `Shell(navigatorKey: key)`, `Tabs(navigatorKeys: [...])`; the key goes to the shell or tabs that stays when an old copy still animates out, so it is never in the tree twice (go_router asserts instead), T(parity_test): "a shell's key reaches its navigator", "a shell that comes back while its old self animates out takes the key; the old one keeps animating on its own key", "each tab gets its own key", "tabs that come back while animating out take the keys", "navigatorKeys must match the tabs" | |

### GetX

| # | Feature | Status | Lucia evidence | Ergonomics |
|---|---|---|---|---|
| X1 | `Get.to / off / offAll` | Y | `push / replace / go` | `Get.to(() => Page())` vs `nav.push(page)` equal |
| X2 | `Get.until / offUntil / popUntil(predicate)` | Y | `nav.backUntil(test)`, `nav.pushAndClear(dest, keep:)`, T(parity_test): "backUntil stops at the first location that passes", "pushAndClear keeps what passes, else clears the stack" | |
| X3 | `offAndToNamed`, `removeRoute(any)` | Y | `nav.replace`, `nav.remove(screen)`, T(parity_test): "remove takes a screen out of the middle" | |
| X4 | Named routes by string | Y | `goUrl('/x')`, `goNamed(name)`; same test as G6 | |
| X5 | Middlewares (priority, `onPageCalled`, `onBindingsStart`, `onPageDispose`, redirect) | Y | `guardPriority:` on screens and `Nav` (lower first, stable), `onEnter:` (onPageCalled/onBindingsStart), `onBuilt:` (onPageBuilt), `onLeave:`, `onDispose:` (onPageDispose, after the exit animation); no cost when unused, T(parity_test): "lower priority runs first; equal ones keep their order", "without priorities, the app guard runs first", "onEnter, onBuilt, onLeave and onDispose, in that order", "a screen replaced by go leaves too", "a failing callback is reported, navigation goes on" | |
| X6 | Bindings | Y | `Screen(stores: [CheckoutStore.new])`, FR-59, `T: stores belong to a screen` | |
| X7 | Transition presets (~15) and `customTransition` | Y | `fade/fadeIn`, `slide/rightToLeft`, `leftToRight`, `upToDown`, `slideUp/downToUp`, `scale`, `zoom`, `size`, `circularReveal`, `none`, `platform` (GetX `native`/`cupertino`), `custom`; all painted by render objects, 0 widget rebuilds per frame; T(parity_test): "<name> moves the page and rebuilds nothing per frame" (9 tests), "iOS: the slide rebuilds nothing per frame" | |
| X8 | `Get.dialog / bottomSheet / snackbar` without context | Y | `nav.dialog/sheet/snack`, `T: a dialog fades in..., snack bars show one at a time` | |
| X9 | `Get.isDialogOpen`, `closeAllSnackbars`, `Get.back(closeOverlays)`, `Get.close(n)` | Y | `nav.isDialogOpen`, `isSheetOpen`, `isSnackOpen`, `closeOverlays()`, `hideSnack()`; `Get.close(n)` is `backUntil`; T(parity_test): "previous, state, dialogs and sheets open, closeOverlays" | |
| X10 | `arguments` | Y | `extra:` | |
| X11 | `parameters` | Y, typed | `Screen1..3`, `Query<T>` | |
| X12 | `Get.nestedKey(id)` | Y | same as G42: `Shell(navigatorKey:)`, `Tabs(navigatorKeys:)` | |
| X13 | `unknownRoute` | Y | `Nav(notFound:)` | |
| X14 | `Get.currentRoute / previousRoute / Get.routing` | Y | `nav.location`, `nav.current`, `nav.stack`, `nav.previous`, `nav.state`; same test as X9 | |
| X15 | `preventDuplicates` | Y | `Nav(preventDuplicates: true)`, T(parity_test): "a push to the top location is ignored when asked" | |
| X16 | `popGesture`, `opaque`, `fullscreenDialog` | Y | `ScreenKind.fullscreenDialog`, platform edge swipe | |
| X17 | `routingCallback` / `Get.observers` | Y | `observers:` (same as G31) | |

### Flutter Navigator 2.0 and platform

| # | Feature | Status | Lucia evidence |
|---|---|---|---|
| F1 | `RouterConfig`, `RouterDelegate`, `RouteInformationParser`, provider | Y | `Nav implements RouterConfig<RouteInformation>`; `_Delegate`, `_Parser`, `_Provider` |
| F2 | Own parser or provider swap | M (by design) | private; fine for the audience |
| F3 | `RestorationMixin` / `restorationScopeId` | Y | FR-65, `T: the detour survives process death` |
| F4 | Predictive back (Android 14+) | Y | `T: Android: the predictive back gesture follows the finger` |
| F5 | `PopScope` | Y | `T: iOS: no swipe back ... past PopScope`, `LeaveGuard` is built on it |
| F6 | Hero | Y | `HeroControllerScope(controller: stack.hero ...)` (views.dart) |
| F7 | Cupertino edge swipe back | Y | `T: iOS: the page slides in; an edge swipe takes it back` |
| F8 | Platform URL handling (`didPushRouteInformation`, `defaultRouteName`) | Y | `_Provider`, `T: off the web, navigation sends the platform nothing` |
| F9 | Material/Cupertino-free (widgets only) | Y, unique | README |
| F10 | Android back button / `popRoute` | Y | `_Delegate.popRoute` |

## 2. Counts

Rows with a final status (G1-G42, X1-X17, F1-F10 = 69 rows):

| | Y | P | M |
|---|---|---|---|
| go_router (42) | 42 | 0 | 0 |
| GetX (17) | 17 | 0 | 0 |
| Flutter (10) | 9 | 0 | 1 (by design) |
| Total (69) | 68 | 0 | 1 |

Before the 2026-12-19 parity work: 39 Y, 19 P, 11 M. No partial rows are left: G42 and X12 (a key per shell and tab navigator) and X5 (guard priority and page lifecycle callbacks) closed in the second pass the same day. F2 stays M by design.

Where Lucia is ahead (no equal in the others): typed path and query parameters without codegen, automatic guard re-run, detour back to the deep link, whole stack in history, leave guard covering `go` and browser back, widgets-only pages with predictive back, no BuildContext for navigation or dialogs.

Where Lucia loses outright: nothing in this table after the parity work. Every gap in section 3 below is now implemented; each row cites its test in `packages/lucia_router/test/parity_test.dart`.

### 2b. Union of the three feature lists (added 2026-12-19, routerwin)

The 42/42 above is a tie by construction: it is go_router's own list. The fair count puts every router against all the lists together: go_router's 42 (G), GetX's 17 (X), and the features only lucia_router has (L, below). The Flutter rows (F) are left out: they are platform plumbing, not router features. Statuses for go_router and GetX were read from `~/.pub-cache/hosted/pub.dev/go_router-18.2.1/lib` and `get-4.7.3/lib` (spot-checked by grep: no `popUntil`, dialogs, `preventDuplicates` or `isDialogOpen` in go_router; GetX has `addPages`, `preventDuplicates`, `isDialogOpen`, `nestedKey`, no `restorationScopeId`), plus the scenario runs in `lucia-router-comparison/RESULTS.md`.

Features only lucia_router has (neither go_router 18.2.1 nor GetX 4.7.3 offers them):

| # | Feature | lucia_router | go_router | GetX |
|---|---|---|---|---|
| L1 | Typed path parameters without code generation | `Screen1<int>('/x/:id')`; `detail('7')` does not compile | needs `go_router_builder` + `build_runner` | `Map<String, String?>` |
| L2 | Typed, validated query parameters without code generation | `Query<int>('page', defaultValue: 1)`, checked when a URL is matched | string map or codegen | string map |
| L3 | Guards re-run by themselves when state they read changes | automatic (S8) | `refreshListenable` you wire up | hand-written worker |
| L4 | Back to the deep link after sign-in with no code in the login page | `to.detour(login)` (S4) | login page calls `go(from)` | by hand |
| L5 | Widgets-only pages (no Material/Cupertino), with the platform transitions, iOS edge swipe and Android predictive back | `package:flutter/widgets.dart` only | pages come from Material/Cupertino | `GetPageRoute` on Material/Cupertino |
| L6 | Every tab's stack restored after process death from one `restorationScopeId` | yes (S9) | the active branch only (S9) | no restoration |
| L7 | A navigator key handed over while an old shell still animates out | never in the tree twice | asserts (duplicate `GlobalKey`) | `nestedKey` has the same `GlobalKey` rule |

go_router on GetX's list: Y X1, X4, X10, X11, X12, X13, X16, X17; P X3 (no removing a route from the middle), X5 (redirect/`onEnter`/`onExit`, no priority or dispose hook), X7 (`CustomTransitionPage`, no presets), X14 (`state.uri`, no previous route); N X2 (`popUntil`), X6 (bindings), X8 (dialogs/sheets/snack bars without context), X9 (open-overlay queries), X15 (`preventDuplicates`).

GetX on go_router's list: Y G1, G2, G3, G6, G12, G15, G23, G25, G28, G31, G32, G33, G35, G39, G40, G41, G42; P G14 (per-page middleware, no app-wide one), G18, G20 (`unknownRoute`, unreachable when `/` is registered), G22, G24 (one page, no parents), G26 (root navigator only), G34 (through `Get.key`), G38 (strings only); N G4, G5, G7, G8, G9, G10, G11, G13, G16, G17, G19, G21, G27, G29, G30, G36, G37.

| Rows | lucia_router | go_router 18.2.1 | GetX 4.7.3 |
|---|---|---|---|
| go_router's list (42) | 42 | 42 | 17 Y, 8 P, 17 N |
| GetX's list (17) | 17 | 8 Y, 4 P, 5 N | 17 |
| lucia_router only (7) | 7 | 0 | 0 |
| **Union (66)** | **66 Y** | **50 Y, 4 P, 12 N** | **34 Y, 8 P, 24 N** |

Read with care: the L rows are, by definition, things only lucia_router has, so they favour it; without them the union of the other two lists (59) is still lucia 59, go_router 50 Y + 4 P, GetX 34 Y + 8 P. Statuses for go_router and GetX come from reading their sources, not from running each feature; a P could be argued up or down by one step. No new feature was added for this count.

## 3. Gaps, ranked, with proposals

All thirteen are implemented as of 2026-12-19 (see the table for tests); the proposals are kept for the record. Rank = adoption blockers first (what a go_router or GetX team hits in the first week), then rarely hit.

### 1. `observers` and a root navigator key (G31, G32, G13, X17)
Blocks Sentry, Firebase Analytics, route-aware widgets (`RouteAware`), `routeObserver`. Highest priority.
```dart
final nav = Nav(
  screens: [...],
  observers: [SentryNavigatorObserver(), routeObserver],  // List<NavigatorObserver>
  navigatorKey: rootKey,                                  // optional GlobalKey<NavigatorState>
);
```
Add `final List<NavigatorObserver> observers` to `Nav`, pass to the root `Navigator` and to each tab or shell navigator. Keep `Lucia.screen` reporting on; document that `LuciaRouteObserver` stays unnecessary.

### 2. Push over the shell: `root: true` (G12)
```dart
final fullPlayer = Screen('/player', () => const Player(), root: true);
nav.push(fullPlayer); // covers the tab bar, tab stacks stay underneath
```
Add `bool root = false` on `ScreenBase`; `_activeLevels` picks the root stack for it. URL and history unchanged.

### 3. Predicate back: `popUntil`, `backWhere` (X2, X3)
```dart
nav.backUntil((uri) => uri.path == '/home');          // stops at first match
await nav.pushAndClear(order(7), keep: (u) => u.path == '/'); // push, then drop all except kept
nav.remove(profile);                                  // remove any entry by screen, not only the top
```
`backTo(screen)` stays; this is the general form built on the same `_transactThen`.

### 4. `onException` and error object (G20, G21)
```dart
Nav(
  screens: [...],
  notFound: (uri) => NotFound(uri),
  onError: (error, uri) => nav.go(home), // guard throw, async guard failure, bad parameter
);
```
Today a throwing async guard has no documented route. Add `Nav.onError` returning `Destination?` (null = show `notFound`/default error page). Also give `notFound` a second form `(uri, error)`.

### 5. `extraCodec` and `initialExtra` (G29, G30, G28)
`extra` is lost on refresh. Smallest honest fix, in Lucia style, is opt-in per call:
```dart
nav.push(checkout, extra: cart, persist: CartCodec()); // Codec<Cart, Object?> saved in the history entry and restoration
Nav(screens: [...], initialExtra: Seed());
```
Without `persist:` behaviour is unchanged and documented as it is now.

### 6. Wildcard and rest paths (G4, G5)
```dart
final files = ScreenRest('/files/*path', (rest) => FileView(rest)); // rest: List<String> or String
Nav(screens: [...], caseSensitive: false, trailingSlash: TrailingSlash.ignore);
```
Implement as a terminal trie node after static and parameter nodes; one canonical URL rule stays.

### 7. String-name navigation (G6, X4)
```dart
nav.goNamed('user', {'id': 42});   // looks up Screen(name: 'user'), typed args checked at runtime
final dest = nav.named('user', {'id': 42}); // Destination for push/guards
```
Runtime-checked, for plugins and deep configs. Typed `user(42)` remains the recommended path; say so in the docs.

### 8. Page-level builder and keys (G22)
```dart
Screen('/photo', () => const Photo(),
  pageBuilder: (context, child, info) => MyPage(key: info.key, child: child));
```
Add `pageBuilder` (receives `PageInfo`: key, uri, name) plus `barrierColor`, `maintainState`, `opaque` on `Screen`.

### 9. `refresh()`, `previous`, `isOpen` queries (G36, X9, X14)
```dart
nav.refresh();                  // re-run all guards now
nav.previous;                   // Uri? below current
nav.isDialogOpen; nav.isSheetOpen;
nav.closeOverlays();            // dialogs, sheets, snack bars
```

### 10. More transition presets (X7)
Add `ScreenTransition.rightToLeft`, `leftToRight`, `zoom`, `size`, `fadeIn`, `circularReveal` (GetX names), each a ~10-line builder. Cheap win for GetX migrants.

### 11. Fragment and state object (G37, G38)
Verify `#fragment` survives `go`, history and parsing, add a test; expose `context.state` returning `NavState(uri, fullPath, matchedLocation, name, extra)`.

### 12. `preventDuplicates` (X15)
`Nav(preventDuplicates: true)` or `nav.push(dest, unique: true)`: ignore a push to the location already on top.

### 13. Redirect trace (G40)
`Nav(debugRedirects: true)` logs each hop of a guard chain through `Lucia.log`.

### Not proposed
- Custom parser/provider (F2): hides the one-URL-per-screen guarantee.
- Locale/theme helpers from GetX: out of scope for a router.

## 4. Ergonomics, task 8 of the scorecard

README (FR-69): Lucia 53 lines / 15 names, go_router 70 / 16, GetX 68 / 17. Not re-measured here (no benches by instruction). The proposals above are written to add no line to that task: every new option is a named optional argument.

## 5. Caveats

- Counts rely on reading source, not running code; items tagged (unverified) could flip to Y.
- Another agent is editing lucia_router, so line references in router.dart may drift.
