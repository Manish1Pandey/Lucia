<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Routing with <code>lucia_router</code></h1>

<p align="center"><b>Typed screens, navigation from anywhere, and guards that follow your stores.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Guide-2F6868?style=flat" alt="Guide"> <img src="https://img.shields.io/badge/read-22%20min-1C3C3C" alt="22 min read"></p>

---

`lucia_router` is optional, like `lucia_net`. It gives you:
- typed screens without code generation;
- navigation from anywhere, without a `BuildContext`;
- results from every pushed screen, dialog and sheet;
- guards that re-run by themselves when your stores change, redirect by screen or by URL, and bring the user back to a deep link after sign-in;
- leave guards: a screen can ask before it is closed;
- typed query parameters, checked like path parameters;
- stores that belong to a screen;
- tabs that keep their state, with any container and tab roots that take parameters;
- the whole stack, pushed screens included, in browser history and in restoration;
- everything go_router and GetX routing offer besides: observers (`RouteAware`, Sentry), screens that open over the tab bar, `backUntil` and `pushAndClear`, an error handler, `extra` that survives a refresh, `*rest` paths, navigation by name, your own `Page` classes, and GetX's transition names.

```yaml
dependencies:
  lucia_router: ^0.8.0
```

`lucia_router` depends only on the Flutter SDK (`package:flutter/widgets.dart`), not on a UI kit. It works the same with `MaterialApp.router`, `CupertinoApp.router` and `WidgetsApp.router`. The examples below use widgets only, so they need no UI kit; in a Material app, write `MaterialApp.router(routerConfig: nav)` and use your usual widgets (`AlertDialog`, `Scaffold`, ...).

## Contents
1. [Screens and the router](#1-screens-and-the-router)
2. [Navigating, and getting results back](#2-navigating-and-getting-results-back)
3. [Nested screens, deep links, query](#3-nested-screens-deep-links-query)
4. [Guards that follow your stores](#4-guards-that-follow-your-stores)
5. [Screen stores](#5-screen-stores)
6. [Tabs and shells](#6-tabs-and-shells)
7. [Dialogs, sheets and snack bars](#7-dialogs-sheets-and-snack-bars)
8. [Transitions](#8-transitions)
9. [Not found, errors, logs and analytics](#9-not-found-errors-logs-and-analytics)
10. [Web history and restoration](#10-web-history-and-restoration)
11. [Testing](#11-testing)
12. [Coming from go_router or GetX](#12-coming-from-go_router-or-getx)

## 1. Screens and the router

Declare each screen once. Screens with path parameters say their types:
- `Screen1<int>` has one parameter;
- `Screen2` and `Screen3` have two and three.

`user(42)` is a typed destination, so `user('42')` does not compile.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final home = Screen('/', () => const Text('Home'));
final user = Screen1<int>('/users/:id', (id) => Text('User $id'));

final nav = Nav(screens: [home, user]);

void main() => runApp(
  WidgetsApp.router(color: const Color(0xFF6750A4), routerConfig: nav),
);
```

Parameter types:
- These work without a reader: `String`, `int`, `double`, `num` and `bool`.
- For an enum, use `Param.of(Color.values)`.
- For any other type, give `Param(parse: ..., format: ...)`.

If a URL has a parameter that doesn't parse (for example `/users/abc`), the router shows the not-found page.

The built-in readers accept only the text they write themselves, so every screen has exactly one URL:
- `/users/16` opens user 16;
- `/users/0x10`, `/users/+16`, `/users/016`, `/users/-0` and `/users/%2016` show the not-found page;
- doubles are written as Dart writes them (`1.5`, `2.0`), so `/size/1.50` and `/size/1e3` are not found, and `NaN` and infinities are refused.

A reader you write with `Param(parse:, format:)` decides for itself what it accepts.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

enum Shade { light, dark }

final theme = Screen1<Shade>(
  '/theme/:shade',
  (shade) => Text('Shade: ${shade.name}'),
  param: Param.of(Shade.values),
);

final day = Screen1<DateTime>(
  '/day/:date',
  (date) => Text('${date.year}-${date.month}-${date.day}'),
  param: Param(
    parse: DateTime.tryParse,
    format: (d) => d.toIso8601String().substring(0, 10),
  ),
);
```

The `Nav` checks its screens when it is created:
- a parameter count that doesn't match the screen type (`Screen1` must have one `:param`);
- two screens with the same path;
- a top-level path that doesn't start with `/`.

Each mistake fails at once with a message that names the screen.

If a screen's builder uses `nav` and `nav` lists that screen, give `nav` its type: `final Nav nav = Nav(...)`. Dart can't infer a type that refers to itself.

## 2. Navigating, and getting results back

| Call | What it does |
|---|---|
| `nav.go(dest)` | Shows `dest` with its parent screens, replacing the stack |
| `nav.push<T>(dest)` | Shows `dest` on top; completes with what it is closed with |
| `nav.replace<T>(dest)` | Shows `dest` in place of the top screen |
| `nav.back([result])` | Closes the top screen, dialog or sheet, like the system back button |
| `nav.backTo(screen)` | Closes everything above `screen` |
| `nav.goUrl('/users/42?tab=2')` | Navigates by URL, for links and deep links |
| `nav.canBack` | Whether back would do something inside the app |
| `nav.backUntil((uri) => ...)` | Closes screens until the top one's location passes the test |
| `nav.pushAndClear<T>(dest, keep: (uri) => ...)` | Closes screens down to the one `keep` passes (all of them without `keep`), then shows `dest` |
| `nav.remove(screen)` | Removes a screen from anywhere in the stack |
| `nav.goNamed('user', params: {'id': 42})` | Navigates by a screen's `name:` (also `pushNamed`, and `named` for a destination) |
| `nav.previous` | The location back would show |
| `nav.state` | The top screen as shown: location, path template, parameters, extra |
| `nav.refresh()` | Runs the current screen's guards again now |

`go` returns no result: it replaces the stack, so no screen is waiting for an answer. A screen that is waiting for a `push` result gets `null` when `go` or `replace` removes the screen it pushed.

These calls work in widgets, stores and services. Inside widgets, `context.nav` is the same `Nav`.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final list = Screen('/', () => const ListPage());
final edit = Screen1<int>('/edit/:id', EditPage.new);
final Nav nav = Nav(screens: [list, edit]);

class ListPage extends StatelessWidget {
  const ListPage({super.key});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () async {
      final saved = await nav.push<bool>(edit(7));
      if (saved ?? false) nav.snack('Saved');
    },
    child: const Text('Edit 7'),
  );
}

class EditPage extends StatelessWidget {
  const EditPage(this.id, {super.key});
  final int id;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => context.nav.back(true),
    child: Text('Save $id'),
  );
}
```

`nav.backUntil`, `nav.pushAndClear` and `nav.remove` are the general forms of `backTo`, for flows such as checkout, where the last step goes back to the cart and drops the steps between:

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final cart = Screen('/cart', () => const Text('Cart'), name: 'cart');
final address = Screen('/address', () => const Text('Address'));
final done = Screen('/done', () => const Text('Thank you'));
final nav = Nav(screens: [cart, address, done], preventDuplicates: true);

// After paying: show "done" over the cart, closing the steps in between.
void paid() => nav.pushAndClear(done, keep: (uri) => uri.path == '/cart');

// From a menu that only knows names.
void openByName() => nav.goNamed('cart');

// Back to the cart, whatever is open above it.
void toCart() => nav.backUntil((uri) => uri.path == '/cart');
```

With `preventDuplicates: true`, a `push` to the location already on top does nothing (a double tap opens one screen). Navigating by name is checked when it runs, not by the compiler, so keep typed destinations (`user(42)`) for your own code and use names where only a string is known.

`Navigator.pop(context, value)` and the app bar's back button deliver results the same way. `PopScope` works for every screen, because back always goes through the innermost navigator.

## 3. Nested screens, deep links, query

Screens in `children:` have relative paths. When `go` or a deep link opens a child screen, the router builds the parent screens below it, so back goes to the parent.

A child screen's parameters include its parents' parameters. In the next example, `review` is a `Screen2<int, int>` and you open it with `review(3, 9)`.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final shop = Screen('/shop', () => const Text('Shop'), children: [item]);
final item = Screen1<int>(
  'items/:id',
  (id) => Text('Item $id'),
  children: [review],
);
final review = Screen2<int, int>(
  'reviews/:review',
  (id, review) => Text('Review $review of item $id'),
);

final nav = Nav(screens: [shop]);

void openReview() => nav.go(review(3, 9)); // stack: shop, item 3, review 9
```

Static segments win over parameters, so `/users/me` matches a `/users/me` screen before it matches `/users/:id`.

Query parameters don't change which screen matches:
- Read them with `context.query['tab']` inside the screen, or with `nav.query`.
- Add them with `screen.withQuery({'tab': '2'})` or `nav.goUrl('/x?tab=2')`.

### Typed query parameters

Declare a query parameter once with `Query<T>`. List it in the screen's `query:` so the router checks it, then read it with `context.param(q)` in the screen, `nav.param(q)` anywhere, or `to.param(q)` in a guard. Write it with `screen.withParam(q, value)`.

- `Query<int>('page', defaultValue: 1)` reads as `1` when it is missing.
- `Query<String?>('q')` reads as `null` when it is missing.
- `Query<int>('id')` (non-nullable, no default) is required.
- `Query.list<String>('tag')` reads `?tag=a&tag=b` as `['a', 'b']`, and an empty list when it is missing.
- Enums and other types take a `param:` (`Param.of(Sort.values)`), like path parameters.

Values are read with the same canonical readers as path parameters. On a screen that lists the parameter, a value that doesn't read (`?page=x`, `?page=02`) or a missing required value shows the not-found page. A screen that doesn't list it reads such a value as its default. A value equal to the default is left out of the URL, so `list.withParam(page, 1)` is just `/list`. Query keys a screen doesn't list (such as `utm_source`) are ignored.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

enum Sort { name, date }

final page = Query<int>('page', defaultValue: 1);
final sort = Query<Sort>(
  'sort',
  defaultValue: Sort.name,
  param: Param.of(Sort.values),
);
final tags = Query.list<String>('tag');

final products = Screen(
  '/products',
  () => Builder(
    builder: (context) => Text(
      'Page ${context.param(page)}, by ${context.param(sort).name}, '
      'tags ${context.param(tags).join(', ')}',
    ),
  ),
  query: [page, sort, tags],
);

final nav = Nav(screens: [products]);

// /products?page=2&sort=date&tag=new&tag=sale
void next() => nav.go(
  products
      .withParam(page, 2)
      .withParam(sort, Sort.date)
      .withParam(tags, ['new', 'sale']),
);
```

`extra:` passes an object with `go` or `push`, and `context.extra<T>()` reads it. `extra` is not in the URL, so it is `null` again after a browser refresh or a process restore, unless you give `Nav(extraCodec: ...)` (section 10). Put ids in the path and keep the data in a store when the screen must survive both.

### Rest paths, letter case, slashes and fragments

- A last segment `*name` takes the rest of the path as one `String`: `Screen1<String>('/files/*path', ...)` opens `/files/docs/a.txt` with `docs/a.txt`. It needs at least one segment, and it is tried after every static and `:param` screen.
- Paths match letter case exactly. `Nav(caseSensitive: false)` also opens `/Users/42`, and shows `/users/42`.
- A trailing or doubled slash (`/users/42/`) opens the screen and the location shows `/users/42`, so each screen keeps one URL. `Nav(trailingSlash: false)` shows the not-found page for it instead.
- `dest.withFragment('bio')` adds `#bio`; `goUrl('/x#bio')` keeps it too. It stays in the location, the browser history and restoration.

`context.navState` gives the screen as it is shown (go_router's `GoRouterState`): `uri`, `path` (the template, `/users/:id`), `name`, `args`, `query`, `fragment`, `extra`, and `error` on the error page. `nav.state` is the same for the top screen.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final files = Screen1<String>('/files/*path', (path) => Text('File $path'));
final help = Screen(
  '/help',
  () => Builder(
    builder: (context) => Text('Section ${context.navState?.fragment}'),
  ),
);
final nav = Nav(screens: [files, help], caseSensitive: false);

void open() {
  nav.go(files('docs/2026/plan.txt')); // /files/docs/2026/plan.txt
  nav.push(help.withFragment('billing')); // /help#billing
}
```

## 4. Guards that follow your stores

A guard is a plain function. It returns one of three things:
- `null` lets the navigation go on;
- a destination redirects there: a screen (`signIn`), a screen with its parameters (`user(7)`), a URL (`Destination.url('/sign-in?reason=expired')`), or a detour (`to.detour(signIn)`, below);
- `Nav.stay` cancels the navigation.

Put a guard on `Nav` to run before every screen, or on a screen to run for that screen and its children. The order is the `Nav` guard first, then each screen from parent to child. To change it, give a priority: `Screen(guardPriority: -1)` or `Nav(guardPriority: 1)`. Lower runs first, and guards with the same priority keep the usual order (all are 0 by default).

A guard that reads a Lucia store runs again by itself whenever that store changes. In the next example, signing out from any part of the app shows the sign-in screen, with no navigation code in `signOut`.

```dart
import 'package:lucia/lucia.dart';
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

class Auth extends Store<bool> {
  Auth() : super(false);
  void signIn() => set(true);
  void signOut() => set(false);
}

final auth = Auth();

final signIn = Screen('/sign-in', () => const Text('Sign in'));
final home = Screen('/', () => const Text('Home'));
final admin = Screen(
  '/admin',
  () => const Text('Admin'),
  guard: (to) async => await isAdmin() ? null : Nav.stay,
);

Future<bool> isAdmin() async => true;

final nav = Nav(
  screens: [signIn, home, admin],
  guard: (to) {
    final atSignIn = identical(to.screen, signIn);
    if (!auth.state) return atSignIn ? null : signIn;
    return atSignIn ? home : null;
  },
);
```

Notes on guards:
- **Async guards:** a guard can be `async`. The current screen stays until it answers. On first launch, the router shows `Nav(loading: ...)` while it waits.
- **What re-runs:** what a guard reads before its first `await` is tracked, along the whole redirect chain (the guard that redirected and the guards of the screen it redirected to). A change to any of it runs the guards again.
- **Redirect loops:** a loop stops after `Nav.redirectLimit` (10) redirects. The error lists the chain (`/a → /b → /a`), goes to crash reporting, and the not-found page shows.
- **URLs:** `Destination.url(location)` works everywhere a destination does: `nav.go`, `nav.push`, and as a guard's answer. An unknown location shows the not-found page.

### Back to the deep link after sign-in

`to.detour(signIn)` redirects to the sign-in screen and remembers where the user was going. The location goes in the sign-in screen's URL (`/sign-in?from=%2Forders%2F7`), so it survives a browser refresh and process death.

The detour ends by itself. While the sign-in screen shows, the router re-runs the guards for the remembered location whenever a store they read changes. As soon as they allow it, it goes there, with its parent screens. The sign-in screen only signs in; it doesn't navigate.

```dart
import 'package:lucia/lucia.dart';
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final signedIn = false.cell;

final signIn = Screen(
  '/sign-in',
  () => GestureDetector(
    onTap: () => signedIn.value = true, // the router takes it from here
    child: const Text('Sign in'),
  ),
);
final home = Screen('/', () => const Text('Home'), children: [order]);
final order = Screen1<int>('orders/:id', (id) => Text('Order $id'));

final nav = Nav(
  screens: [signIn, home],
  guard: (to) => signedIn.value || identical(to.screen, signIn)
      ? null
      : to.detour(signIn),
);

// Signed out, a link to /orders/7 shows /sign-in?from=%2Forders%2F7.
// Signing in shows Order 7, with Home below it.
```

Details:
- `nav.detourFrom` is the remembered location while a detour shows, and `null` otherwise.
- `nav.endDetour()` goes there by hand, and `nav.endDetour(orElse: home)` goes to `home` when no detour shows (the initial location without `orElse`). Use it when the condition is not in a store, or with `Nav(autoEndDetour: false)`.
- Detours chain: a guard that sends the signed-in user on to `/terms` with `to.detour(terms)` keeps the original location, and accepting the terms ends there.
- `Nav(detourKey: 'next')` changes the query key (default `from`).
- Only a path in the app (starting with `/`) is followed, never another site.

### Leaving a screen

A screen can ask before it is closed, for example to keep unsaved changes. The check returns `true` to let the screen go and `false` to keep it, and it can be `async` to ask the user.

It is asked for every way of leaving: the back button, the iOS edge swipe, the Android predictive back gesture, the browser's back button, `nav.back`, `nav.go`, `nav.replace`, `nav.backTo` and selecting the current tab again. Switching to another tab doesn't close the screen, so it isn't asked.

There are two ways to add one:
- `leave:` on a screen always asks;
- a `LeaveGuard` widget inside the screen asks only while `enabled` is true. While it is false, leaving is free and the back gestures work as usual.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final dirty = false.cell;

final home = Screen('/', () => const Text('Home'));
final edit = Screen(
  '/edit',
  () => Watch(
    (_) => LeaveGuard(
      enabled: dirty.value,
      check: (to) async =>
          await nav.dialog<bool>(const Text('Discard changes?')) ?? false,
      child: GestureDetector(
        onTap: () => dirty.value = true,
        child: const Text('Edit'),
      ),
    ),
  ),
);
final payment = Screen(
  '/pay',
  () => const Text('Paying…'),
  leave: (to) => false, // never leaves until it is done
);

final Nav nav = Nav(screens: [home, edit, payment]);
```

How it behaves:
- `LeaveGuard` is a `PopScope` for back, with the same rules: system back and `Navigator.maybePop` ask, `Navigator.pop` doesn't.
- `to` is where the app is going: the screen below for back, the target for `go`. It is `null` when back would leave the app.
- When the browser goes back and the screen says no, the screen stays and the address bar shows its URL again.
- Ask with `nav.dialog` or `nav.sheet`. A navigation started while the check waits cancels the one being checked.
- Guard redirects that follow a store change (signing out) and `nav.screens = [...]` don't ask: the state says the screen can't stay.
- A `LeaveGuard` inside `nav.dialog` or `nav.sheet` asks before that dialog closes.

### Page lifecycle

A screen can hear four moments of its page, like GetX's middleware hooks:
- `onEnter`: the screen joined the stack, before its page is built (GetX `onPageCalled`, `onBindingsStart`);
- `onBuilt`: after the first frame that shows it (GetX `onPageBuilt`);
- `onLeave`: the screen left the stack, while its page may still animate out;
- `onDispose`: its page is gone, after the exit animation (GetX `onPageDispose`).

Each gets the screen's `NavState` (its URL, arguments, query and `extra`). A callback that throws goes to crash reporting and the navigation goes on. Screens without callbacks cost nothing.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final events = <String>[]; // or your analytics

final home = Screen('/', () => const Text('Home'));
final report = Screen1<int>(
  '/reports/:id',
  (id) => Text('Report $id'),
  onEnter: (state) => events.add('opening ${state.uri}'),
  onBuilt: (state) => events.add('report ${state.args.single} on screen'),
  onLeave: (state) => events.add('leaving ${state.path}'),
  onDispose: (state) => events.add('report ${state.args.single} gone'),
);

final nav = Nav(screens: [home, report]);
```

Screen stores (`stores:`, next section) are the place for state that lives as long as the screen; the callbacks suit logs, analytics and one-off work.

## 5. Screen stores

`stores:` takes the same factories as `Scope`. The stores are:
- created when the screen is shown;
- readable by that screen and by every screen above it;
- disposed after the screen has finished leaving, so its exit animation never reads a disposed store.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

class Basket extends Store<List<int>> {
  Basket() : super(const []);
  void add(int id) => set([...state, id]);
}

final checkout = Screen(
  '/checkout',
  () => Builder(
    builder: (context) {
      final basket = context.of<Basket>();
      return Watch((_) => Text('${basket.state.length} item(s)'));
    },
  ),
  stores: [Basket.new],
  children: [pay],
);

final pay = Screen(
  'pay',
  () => Builder(
    builder: (context) => GestureDetector(
      onTap: () => context.of<Basket>().add(1), // the checkout's Basket
      child: const Text('Pay'),
    ),
  ),
);

final nav = Nav(screens: [checkout]);
```

## 6. Tabs and shells

`Tabs` gives each tab its own stack, and keeps each tab's screens and state while you switch.

The builder gets a `TabsView` with these members:
- `tabs.view` shows the tabs' content;
- `tabs.index` is the selected tab;
- `tabs.select(i)` switches tabs. Selecting the tab that is already selected goes back to its first screen.

Hidden tabs don't rebuild (FR-25). Back on a tab's first screen goes to the first tab, then leaves the app. Pass `backToFirst: false` to leave the app at once.

The router rebuilds only what a navigation changes: a push inside a tab rebuilds that tab's navigator, not the tab bar or the other tabs, and a tab switch rebuilds the frame without touching the tabs' navigators. So the `builder` runs again when the selected tab changes; if the frame shows something else about the location (a title from `nav.location`), wrap that part in `Watch`, which follows `nav.current`.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final feed = Screen('/feed', () => const Text('Feed'));
final me = Screen('/me', () => const Text('Me'), children: [settings]);
final settings = Screen('settings', () => const Text('Settings'));

final nav = Nav(
  initial: '/feed',
  screens: [
    Tabs(
      tabs: [feed, me],
      // In a Material app: Scaffold(body: tabs.view, bottomNavigationBar:
      // NavigationBar(selectedIndex: tabs.index, onDestinationSelected:
      // tabs.select, ...)).
      builder: (context, tabs) => Column(
        children: [
          Expanded(child: tabs.view),
          Row(
            children: [
              for (final (i, label) in ['Feed', 'Me'].indexed)
                Expanded(
                  child: GestureDetector(
                    onTap: () => tabs.select(i),
                    child: Text(label, textAlign: TextAlign.center),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  ],
);
```

Pushing a screen that is inside a tab opens it in that tab, and the tab bar stays visible. Pushing a top-level screen covers the tabs. A screen inside a tab with `root: true` (go_router's `parentNavigatorKey`) opens over the tab bar too, while its parent screens stay in the tab; back shows them with the tab bar again:

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final player = Screen1<int>(
  'player',
  (id) => Text('Full-screen player $id'),
  root: true,
);
final song = Screen1<int>(
  'songs/:id',
  (id) => Text('Song $id'),
  children: [player],
);
final music = Screen('/music', () => const Text('Music'), children: [song]);
final me = Screen('/me', () => const Text('Me'));

final nav = Nav(
  initial: '/music',
  screens: [
    Tabs(
      tabs: [music, me],
      builder: (context, tabs) => tabs.view,
      // One observer per tab navigator (RouteAware, analytics).
      observers: (tab) => [NavigatorObserver()],
    ),
  ],
);

void play() => nav.push(player(7)); // covers the tab bar
```

Your own keys reach the nested navigators from outside them: `Tabs(navigatorKeys: [...])` has one key per tab (the list must have as many keys as tabs) and `Shell(navigatorKey: key)` one for the shell. `key.currentState` is null until the tab or shell is first shown.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final musicKey = GlobalKey<NavigatorState>();
final meKey = GlobalKey<NavigatorState>();
final docsKey = GlobalKey<NavigatorState>();

final music = Screen('/music', () => const Text('Music'));
final me = Screen('/me', () => const Text('Me'));
final docs = Screen('/docs', () => const Text('Docs'));

final nav = Nav(
  initial: '/music',
  screens: [
    Tabs(
      tabs: [music, me],
      builder: (context, tabs) => tabs.view,
      navigatorKeys: [musicKey, meKey],
    ),
    Shell(
      builder: (context, child) => child,
      navigatorKey: docsKey,
      children: [docs],
    ),
  ],
);

bool musicCanGoBack() => musicKey.currentState?.canPop() ?? false;
```

When a shell or tabs leaves and comes back before its exit animation ends, two copies are on screen for a moment. The key always belongs to the one that stays (Flutter moves the navigator state along with the key, and that navigator shows the new pages at once), and the copy that leaves animates out on a key of its own, so the key is never in the tree twice. In go_router, a reused `navigatorKey` in this case is an error.

### Tab roots with parameters

A tab's first screen can take path parameters, such as a team's page. It opens with them from a link (`/teams/7`), from `initialOf` when the tab is selected for the first time, or with `tabs.select(i, team(7))`. `tabs.select(i, dest)` opens tab `i` at any screen of that tab, with its parents; a screen of another tab throws an `ArgumentError`.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

int myTeam = 7;

final feed = Screen('/feed', () => const Text('Feed'));
final team = Screen1<int>('/teams/:id', (id) => Text('Team $id'));

final nav = Nav(
  initial: '/feed',
  screens: [
    Tabs(
      tabs: [feed, team],
      // Tab 1 opens at the user's own team; tab 0 at its first screen.
      initialOf: (i) => i == 1 ? team(myTeam) : null,
      builder: (context, tabs) => Column(
        children: [
          Expanded(child: tabs.view),
          GestureDetector(
            onTap: () => tabs.select(1, team(3)), // tab 1, team 3
            child: const Text('Team 3'),
          ),
        ],
      ),
    ),
  ],
);
```

### Other tab containers

By default the tabs' navigators sit in an `IndexedStack`. `container:` lays them out any other way: it gets the `TabsView` and the list of navigators (an empty box for a tab not opened yet), and what it returns is `tabs.view`. Each navigator keeps itself alive inside a scrolling container, so the tabs keep their stacks and state in a `PageView` too, and restoration works the same. A container can also build only `children[tabs.index]`; the stacks are kept, the widget state of hidden tabs isn't.

`lazy: false` opens every tab's first screen with the tabs (when its guards allow it at once), so a `PageView` can swipe to a tab that was never selected.

### Heroes in tabs and shells

Each tab's navigator (and a `Shell`'s) gets its own hero controller, so `Hero` widgets fly inside tabs. That costs a walk over the page being left on every push and pop. An app that uses no `Hero` inside its tabs can turn it off with `Tabs(heroes: false)` or `Shell(heroes: false)`: those navigators then get no hero controller. The default is `true`, and the root navigator keeps the one your `MaterialApp` or `CupertinoApp` gives.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final feed = Screen('/feed', () => const Text('Feed'));
final me = Screen('/me', () => const Text('Me'));

final nav = Nav(
  initial: '/feed',
  screens: [
    Tabs(
      tabs: [feed, me],
      lazy: false,
      container: (context, tabs, children) => SwipeTabs(
        index: tabs.index,
        onPage: tabs.select,
        children: children,
      ),
      builder: (context, tabs) => tabs.view,
    ),
  ],
);

/// A PageView that follows the selected tab.
class SwipeTabs extends StatefulWidget {
  const SwipeTabs({
    super.key,
    required this.index,
    required this.onPage,
    required this.children,
  });

  final int index;
  final ValueChanged<int> onPage;
  final List<Widget> children;

  @override
  State<SwipeTabs> createState() => _SwipeTabsState();
}

class _SwipeTabsState extends State<SwipeTabs> {
  late final controller = PageController(initialPage: widget.index);

  @override
  void didUpdateWidget(SwipeTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (controller.hasClients && controller.page?.round() != widget.index) {
      controller.jumpToPage(widget.index);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageView(
    controller: controller,
    onPageChanged: widget.onPage,
    children: widget.children,
  );
}
```

`Shell(builder: (context, child) => ..., children: [...])` puts a frame, such as a side menu, around a group of screens. It doesn't keep separate stacks.

## 7. Dialogs, sheets and snack bars

You don't need a `BuildContext` for these, and they work from stores:
- `nav.dialog<T>(widget)` and `nav.sheet<T>(widget)` complete with the value they are closed with;
- `nav.snack('Saved')` shows a snack bar. It also takes a `Snack` (a duration, an action button, colours) or any widget as the message. Snack bars show one at a time, over every screen and dialog, and can be swiped down; `nav.hideSnack()` hides the one on screen.

The router draws these itself, with widgets only:
- a dialog fades in over a barrier; tapping the barrier closes it with `null` (pass `barrierDismissible: false` to stop that);
- a sheet slides up from the bottom, is as tall as its content (up to the screen) and at most 640 wide, and closes from the barrier or when dragged down;
- the snack bar sits at the bottom of the screen and hides itself after 4 seconds (with an action and a screen reader on, it stays until used).

`nav.isDialogOpen`, `nav.isSheetOpen` and `nav.isSnackOpen` tell what is open; `nav.closeOverlays()` closes every dialog and sheet (each completes with `null`) and every snack bar, as GetX's `closeOverlays` does.

`Nav(style: NavStyle(...))` sets their colours, the sheet's width and corners, and the text style. Colours you leave out follow the platform's light or dark mode. Content that needs a Material ancestor, such as a `ListTile` in a sheet, gets one with `NavStyle(sheetFrame: (context, child) => Material(child: child))`.

To give a dialog or sheet its own URL, use `kind: ScreenKind.dialog` or `ScreenKind.sheet` on a screen. It is then a screen like any other: deep-linkable, pushed with a result, and kept in history.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final home = Screen('/', () => const Text('Home'));
// Any widget can be the dialog, such as Material's AlertDialog.
final confirm = Screen(
  '/confirm',
  () => Center(
    child: GestureDetector(
      onTap: () => nav.back(true),
      child: const Text('Delete? Tap to confirm'),
    ),
  ),
  kind: ScreenKind.dialog,
);
final Nav nav = Nav(screens: [home, confirm]);

Future<void> delete() async {
  final sure = await nav.push<bool>(confirm) ?? false;
  final name = await nav.dialog<String>(const Center(child: Text('Name?')));
  if (!sure || name == null) return;
  nav.snack(
    Snack(
      Text('Deleted $name'),
      action: SnackAction(label: 'Undo', onPressed: () => restore(name)),
    ),
  );
}

void restore(String name) {}
```

## 8. Transitions

`transition:` can be set on a screen, or as the default on `Nav`:
- `ScreenTransition.platform` is the default, and follows the platform:
  - iOS and macOS: the page slides in from the side over the page below, which moves a third of the way out. A swipe from the left edge takes it back, following the finger (not on the first screen, a full-screen dialog, or a screen whose `PopScope` says no).
  - Android: the page fades in while sliding forward, and the page below fades back. The Android 14+ predictive back gesture shrinks the page under your finger before it goes, and is cancelled if you let go early (the app's manifest needs `android:enableOnBackInvokedCallback="true"`).
  - Windows, Linux and Fuchsia: the page zooms in.
  - `NavStyle(platform: TargetPlatform.iOS)` picks one platform's transitions everywhere.
- `ScreenKind.fullscreenDialog` screens slide up from the bottom and can't be swiped away; app bars show a close button for them.
- `fade`, `slide`, `slideUp`, `scale`, `none`, `leftToRight`, `upToDown`, `zoom`, `size` and `circularReveal` are built in, and GetX's names work too: `fadeIn`, `rightToLeft` (`slide`), `downToUp` (`slideUp`).
- `ScreenTransition.custom(builder)` takes your own builder.
- `duration:` sets the time.

The built-in and platform transitions are each painted by one render object: while they run, no widget rebuilds.

Page options on a screen:
- `opaque: false` keeps the screen below visible under a see-through screen; `barrierColor:` dims it and `barrierDismissible: true` closes the screen on a tap there;
- `maintainState: false` lets a covered screen drop its state;
- `pageBuilder: (state, child) => ...` builds the screen's `Page` with your own page class (go_router's `pageBuilder`); give it `key: state.pageKey`.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final photo = Screen(
  '/photo',
  () => const Text('Photo'),
  transition: ScreenTransition.fade,
  duration: const Duration(milliseconds: 200),
);
final nav = Nav(screens: [photo], transition: ScreenTransition.slide);
```

## 9. Not found, errors, logs and analytics

`Nav(notFound: (uri) => ...)` builds the page for an unknown location or a bad parameter. The default page shows "Page not found" and the missing path, with a back button when there is a screen to go back to.

Every navigation is reported through Lucia's services (see `services.md`):
- `Lucia.screen(name)` for the screen now visible, including tabs and shells. This sends an analytics screen view and writes a debug log line.
- A crash-report breadcrumb.

The report is sent with the frame after the one that shows the new screen, so logging, analytics and crash breadcrumbs never delay the screen's first frame. In a widget test it has arrived after `pumpAndSettle()` (or a second `pump()`).

The name is the screen's `name:`, or its path template (`/users/:id`). It never contains real ids.

`nav.current` is a store holding the location, so `Watch` rebuilds when it changes. Don't add `LuciaRouteObserver` when you use `Nav`: `Nav` already reports screens.

A navigation fails when a guard throws, when guards redirect too many times (`Nav.redirectLimit`), or when a guard redirects to a screen the `Nav` does not have. The error goes to `Lucia.recordError`, then:
- `Nav(onError: (error, uri) => ...)` may return a destination to go to instead (go_router's `onException`), or `null`;
- the error page shows: `Nav(errorPage: (uri, error) => ...)`, or `notFound` when it is not given.

`Nav(debugRedirects: true)` logs, in debug builds, each navigation's guard chain and where it ended (`route /orders → /login: show /login`).

Navigator observers (Sentry, Firebase, `RouteObserver` for `RouteAware`) go in `Nav(observers: [...])` for the root navigator, `Tabs(observers: (tab) => [...])` for each tab's navigator and `Shell(observers: () => [...])` for a shell's. An observer watches one navigator, so tabs and shells make their own. `nav.navigatorKey` (or your own key, `Nav(navigatorKey: key)`) reaches the root navigator from code outside the screens.

```dart
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

final routes = RouteObserver<ModalRoute<void>>();
final home = Screen('/', () => const Text('Home'));
final nav = Nav(
  screens: [home],
  observers: [routes],
  onError: (error, uri) => home,
  errorPage: (uri, error) => Text('Could not open ${uri.path}'),
);
```

## 10. Web history and restoration

Every change saves the whole stack in the browser history entry, including tabs and pushed screens:
- Back, forward and refresh bring back that exact stack. Screens that are in both the old and the new stack are kept, with their state.
- `replace` replaces the entry instead of adding one.
- A shared link opens the screen with its parent screens.

These were checked in Chrome with `tool/browser_check.mjs`.

`Nav(extraCodec: codec)` saves each screen's `extra` in the history entry and in restoration too (go_router's `extraCodec`): a `Codec<Object?, Object?>` that turns an extra into JSON-like values (`null`, `bool`, `num`, `String`, `List`, `Map`) and back. `Nav(initialExtra: ...)` is the extra of the first screen when the app starts at `initial`.

On Android and iOS, `restorationScopeId: 'app'` on `MaterialApp.router`, `CupertinoApp.router` or `WidgetsApp.router` brings back the full stack after the OS kills the app. No ids are needed per screen.

## 11. Testing

Use the same `Nav` in widget tests. `nav.location` and `nav.stack` show where you are.

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';
import 'package:flutter/widgets.dart';

void main() {
  testWidgets('opens a user', (tester) async {
    final home = Screen('/', () => const Text('Home'));
    final user = Screen1<int>('/users/:id', (id) => Text('User $id'));
    final nav = Nav(screens: [home, user]);
    addTearDown(nav.dispose);
    await tester.pumpWidget(
      WidgetsApp.router(color: const Color(0xFF6750A4), routerConfig: nav),
    );

    final result = nav.push<String>(user(42));
    await tester.pumpAndSettle();
    expect(find.text('User 42'), findsOneWidget);
    expect(nav.stack, ['/', '/users/42']);

    await nav.back('ok');
    expect(await result, 'ok');
  });
}
```

## 12. Coming from go_router or GetX

| go_router | GetX | Lucia |
|---|---|---|
| `GoRoute(path:, builder: (c, s) => ...)` | `GetPage(name:, page: () => ...)` | `Screen('/x', () => ...)` |
| `state.pathParameters['id']` (String) | `Get.parameters['id']` (String) | `Screen1<int>('/x/:id', (id) => ...)` |
| typed routes: `go_router_builder` + `build_runner` | none | built in |
| `context.go('/x')`, `context.push<T>('/x')` | `Get.offAllNamed('/x')`, `Get.toNamed<T>('/x')` | `nav.go(x)`, `nav.push<T>(x)`, from anywhere |
| `context.pop(v)` | `Get.back(result: v)` | `nav.back(v)` |
| `redirect` + `refreshListenable` | `GetMiddleware.redirect` (does not re-run) | `guard:`, re-runs when the stores it reads change |
| `redirect` returning a location string | `RouteSettings(name:)` | `Destination.url('/x')` |
| `redirect` to `/login?from=...`, then `go(from)` on the login page | by hand | `to.detour(login)`: back by itself after sign-in |
| `onEnter` | `redirect` returning settings | guard returning `Nav.stay` |
| `onExit` | `PopScope` / `WillPopScope` (back only) | `leave:` or `LeaveGuard`: back, gestures, browser back, `go`, `backTo` |
| `StatefulShellRoute.indexedStack` + branches | none (`IndexedStack` by hand) | `Tabs(tabs: [...], builder: ...)` |
| `navigatorContainerBuilder` | by hand | `Tabs(container: ...)` |
| typed query parameters: `go_router_builder` + `build_runner` | `Get.parameters` (String) | `Query<int>('page')` + `context.param(page)` |
| `ShellRoute` | `Get.nestedKey(id)` | `Shell` |
| `ShellRoute(navigatorKey:)`, `StatefulShellBranch(navigatorKey:)` | `Get.nestedKey(id)` | `Shell(navigatorKey:)`, `Tabs(navigatorKeys:)` |
| none | `GetMiddleware.priority`, `onPageCalled`, `onPageBuilt`, `onPageDispose` | `guardPriority:`, `onEnter:`, `onBuilt:`, `onLeave:`, `onDispose:` |
| `extra` (with a codec for the web) | `arguments` | `extra:` + `context.extra<T>()` |
| none | `Bindings` | `stores:` |
| none | `Get.dialog`, `Get.bottomSheet`, `Get.snackbar` | `nav.dialog`, `nav.sheet`, `nav.snack` |
| its docs: imperative navigation "is known to cause issues with the browser history" | no web history documented | whole stack in history and restoration |
| `restorationId` per shell and page builder | none | `restorationScopeId: 'app'` only |
| `errorBuilder` / `onException` | `unknownRoute` | `notFound:`, `errorPage:`, `onError:` |
| `routingConfig` | none | `nav.screens = [...]` |
| `observers`, `navigatorKey` | `navigatorObservers`, `Get.key` | `observers:`, `navigatorKey` |
| `parentNavigatorKey: rootKey` | none | `root: true` |
| `extraCodec`, `initialExtra` | none | `extraCodec:`, `initialExtra:` |
| `/files/*rest`, `caseSensitive:` | none | `'/files/*path'`, `caseSensitive:`, `trailingSlash:` |
| `goNamed(name, pathParameters:)` | `Get.toNamed('/x')` | `nav.goNamed(name, params:)` |
| `pageBuilder`, `CustomTransitionPage` | `GetPage(transition:)` | `pageBuilder:`, `transition:`, `opaque:`, `barrierColor:` |
| `refresh()` | none | `nav.refresh()` |
| `GoRouterState` | `Get.routing` | `context.navState`, `nav.state`, `nav.previous` |
| none | `Get.until`, `Get.offNamedUntil`, `Get.removeRoute` | `nav.backUntil`, `nav.pushAndClear`, `nav.remove` |
| none | `Get.isDialogOpen`, `Get.closeAllSnackbars`, `closeOverlays` | `nav.isDialogOpen`, `nav.isSheetOpen`, `nav.closeOverlays()` |
| none | `preventDuplicates` | `Nav(preventDuplicates: true)` |
| `debugLogDiagnostics` | `enableLog` | `Nav(debugRedirects: true)` |

---

**Where next:** [Network](network.md) · [Start](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
