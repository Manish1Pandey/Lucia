# Ease scorecard: Lucia vs GetX (FR-43)

The same eight tasks written in Lucia 0.6 and GetX 4.7.3. The GetX side follows GetX's own README
(`.obs`, `Get.put`, `Obx`, `GetX<C>(init:)`, `StateMixin` + `obx`, `debounce` worker,
`onInit` / `onClose`, `GetConnect`), with the type annotations this project's lints
require. Both sides are formatted with `dart format`.
Both sides pass the same behaviour tests (`test/scorecard/behaviour_test.dart` and
`api_behaviour_test.dart`, `routing_behaviour_test.dart`, 23 tests:
the same text on screen, the debounce, latest answer wins, timer stopped, paid / declined;
task 7 against a real local HTTP server, `test/scorecard/api_behaviour_test.dart`).

Counted: code lines and tokens, without imports, comments and blank lines. A string
literal is one token. Run `python3 tool/scorecard.py` to recount.

| Task | Lucia lines | GetX lines | Lucia tokens | GetX tokens | Fewer tokens | Shorter |
|---|---:|---:|---:|---:|---:|---|
| Counter | 8 | 11 | 56 | 63 | 11% | Lucia |
| Async load: loading / error / empty / data | 14 | 24 | 108 | 168 | 36% | Lucia |
| Debounced search, latest answer wins | 18 | 25 | 138 | 181 | 24% | Lucia |
| Screen-scoped object, cleaned up when gone | 10 | 16 | 83 | 104 | 20% | Lucia |
| One-off submit with status | 12 | 26 | 93 | 191 | 51% | Lucia |
| Unit test of the load | 7 | 8 | 59 | 72 | 18% | Lucia |
| API call: typed JSON, auth header, loading / error / data | 18 | 42 | 128 | 292 | 56% | Lucia |
| Routing: sign-in guard, typed screen with a result, two tabs | 53 | 68 | 323 | 366 | 12% | Lucia |
| **Total** | **140** | **220** | **988** | **1437** | **31%** | |

## Learning curve: library names you must know

Every name the code uses from the library (classes, methods, getters, named
parameters), counted per task and once over all tasks. Dart and Flutter names
(`Text`, `Future`, ...) and names the code declares itself are not counted.

| Task | Lucia: library names to know | GetX: library names to know |
|---|---|---|
| Counter | 3: Scope, cell, watch | 5: Get, GetxController, Obx, obs, put |
| Async load: loading / error / empty / data | 9: AsyncStore, Scope, data, empty, error, load, loading, watch, when | 14: Get, GetxController, RxStatus, StateMixin, change, empty, error, obx, onEmpty, onError, onInit, onLoading, put, success |
| Debounced search, latest answer wins | 7: AsyncData, AsyncStore, Scope, data, debounced, load, watch | 9: Get, GetxController, Obx, assignAll, debounce, obs, onInit, put, time |
| Screen-scoped object, cleaned up when gone | 5: Disposable, Scope, cell, dispose, watch | 7: GetX, GetxController, builder, init, obs, onClose, onInit |
| One-off submit with status | 8: AsyncData, AsyncError, AsyncLoading, Mutation, Scope, error, run, watch | 12: Get, GetxController, Obx, RxStatus, Rxn, error, errorMessage, isError, isLoading, loading, put, success |
| Unit test of the load | 1: data | 2: isSuccess, onInit |
| API call: typed JSON, auth header, loading / error / data | 12: AsyncStore, AuthInterceptor, Net, Scope, as_, data, error, interceptors, load, loading, watch, when | 19: Get, GetConnect, GetxController, RxStatus, StateMixin, addRequestModifier, change, decoder, error, hasError, headers, httpClient, obx, onError, onInit, onLoading, put, statusText, success |
| Routing: sign-in guard, typed screen with a result, two tabs | 15: Cell, Nav, Screen, Screen1, Tabs, Watch, back, builder, cell, guard, push, screen, screens, select, view | 17: Get, GetMaterialApp, GetMiddleware, GetPage, Obx, Rxn, back, getPages, initialRoute, middlewares, obs, offAllNamed, page, parameters, redirect, result, toNamed |
| **All tasks (distinct)** | **36** | **49** |

## Routing: Lucia vs go_router vs GetX (FR-69)

Task 8 also written with go_router: start signed out, a guard sends you to sign-in,
signing in goes home, open product 7 (typed `int` id) and get "bought" back, two tabs
that keep their state, signing out from the Account tab returns to sign-in. All three
pass `test/scorecard/routing_behaviour_test.dart`. go_router's typed routes need code
generation, so its side uses its string paths; GetX has no stateful tabs or guards that
follow the state, so its side switches tabs by hand and navigates after sign in / out.

| Library | Lines | Tokens | Library names to know |
|---|---:|---:|---|
| Lucia (lucia_router) | 53 | 323 | 15: Cell, Nav, Screen, Screen1, Tabs, Watch, back, builder, cell, guard, push, screen, screens, select, view |
| go_router 18.2.1 | 70 | 379 | 16: GoRoute, GoRouter, StatefulShellBranch, StatefulShellRoute, branches, builder, goBranch, indexedStack, matchedLocation, path, pathParameters, pop, push, redirect, refreshListenable, routes |
| GetX 4.7.3 | 68 | 366 | 17: Get, GetMaterialApp, GetMiddleware, GetPage, Obx, Rxn, back, getPages, initialRoute, middlewares, obs, offAllNamed, page, parameters, redirect, result, toNamed |

Code: `lib/scorecard/lucia/`, `lib/scorecard/getx/`, `lib/scorecard/go_router/`, task 6 in
`test/scorecard/`.
