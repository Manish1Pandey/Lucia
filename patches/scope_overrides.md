# Scope overrides (test seeding / fakes)

Patch: `scope_overrides.patch`. It is made against ~/Desktop/Lucia as synced at 02:17 on 2026-12-19, after the speed agent's changes, and `patch -p1 --dry-run` applies it cleanly to the live tree. Apply it from ~/Desktop/Lucia with `patch -p1 < patches/scope_overrides.patch`.
Optional: `scope_overrides_comparison_test.patch`, applied from ~/Desktop/Lucia/benchmarks/comparison with `patch -p1`. It rewrites the seeded-cart testability test to use the new API and adds lucia_test as a dev dependency.

## Problem
A screen that creates its own stores (`Scope(create: [() => Results.data(const []), Cart.new])`) could not be given a starting cart or a fake store in a test, because the inner Scope's `create` hides any `Scope.value` above it.

## API
```dart
// lucia_test: one line
await tester.pumpWithStores(app(LuciaShop(FakeApi())), stores: [cart]);

// flutter_lucia widget (what pumpWithStores wraps)
Scope.override(
  stores: [cart, fakeResults],                      // matched by the type being read
  refs: [authRef.overrideWith(fakeAuth),            // one StoreRef, type-checked
         productRef('p1').overrideWith(fakeP1)],    // one family member
  child: const ShopPage(),
)
```
- **Matching without calling the real factory.** When any Scope below is about to create the type being read (through `context.of<T>()` or `Scope.read()` in a factory), it first asks the nearest `Scope.override` above it. It takes the store in `stores` that is a `T` and never calls its own factory. If two stores match, the one whose exact type is `T` wins. Otherwise it reports a clear error. This works with the existing `create: [Cart.new]` syntax and needs no typed `Create<T>` wrapper.
- **Refs.** A ref override is matched in three places: by `==` (family and key) for `ref.of(context)` and `ref.read()` inside factories; by `identical(ref.create, entry.factory)` where a Scope registers `ref.create`; and for family entries by key (preferring `identical(family.create, factory)`, else value type). Other family members are made as usual.
- **Provided directly too.** Where no Scope below creates the type, `stores` act like `Scope.value`, so `StoreRef<T>.of(context)` returns the override and the app-wide instance is never made.
- **Ownership.** Overridden instances never enter the scope's dispose list, so the scope does not dispose them. `pumpWithStores` disposes them at test end via `addTearDown`; pass `dispose: false` to keep them.
- **Cannot be left on in production:**
  1. `Scope.override` and `overrideWith` are `@visibleForTesting`, so the analyzer warns in `lib/`.
  2. `Scope.override` throws a FlutterError when the binding is not a `*TestWidgetsFlutterBinding`, so a debug run of the app fails at once.
  3. `if (kReleaseMode) return child;` means release builds compile it away.
- **Limit (documented).** Overrides only reach what is looked up through the widget tree. `ref.instance`, or `ref.read()` outside a factory, still gets the app-wide instance.

## Files
- `flutter_lucia/lib/src/scope.dart`:
  - adds `Scope.override`, the `RefOverride` class and `StoreRefOf.overrideWith`.
  - adds a static `_overrides` count of mounted override scopes.
  - while that count is 0, store creation and `_findRef` pay one int compare; the `context.of` hit path is byte-identical.
  - the override work is in separate `@pragma('vm:never-inline')` methods.
  - the `@override` on `createState` becomes `@core.override`, because inside `Scope` the bare name now resolves to the static method.
- `flutter_lucia/lib/flutter_lucia.dart`: exports `RefOverride`.
- `lucia/lib/src/core/store_ref.dart`: adds the internal `storeRefFamilyCreate(ref)` and the private `StoreFamilyRef._create` getter, which avoids a covariance check failure. Neither is exported from lucia.dart.
- `lucia_test`:
  - adds `pumpWithStores` (an extension on WidgetTester) in `lib/lucia_test.dart`.
  - adds a `flutter_lucia` dependency in `pubspec.yaml`. It is our own package, so the zero-third-party rule still holds.
  - updates the dependency sentence in `README.md`.
- `doc/guide.md`: adds the section 9 subsection "Seeding and faking the stores a screen creates", whose snippet is compiled and run by docs_test, and updates the lucia_test row in the package table.
- Tests:
  - `flutter_lucia/test/v09_scope_override_test.dart`, 11 tests:
    - seeded cart shows `Cart: 2` on the first frame and `Cart.new` is never called.
    - fake results AsyncCell.
    - overrides are not disposed while the scope's own stores are.
    - nested scopes, with the dependency replaced deep inside.
    - nearest override wins.
    - StoreRef global replaced by a store or by `overrideWith`, with no app-wide instance made.
    - `ref.read()` in a factory, and `create: [ref.create]`.
    - family member override: global, `productRef.create` and `Product.new` entries; others made as usual; not disposed.
    - no override means unchanged behaviour, and no trace after an override is removed.
    - ambiguity error.
    - exact type beats subtype.
  - `lucia_test/test/pump_with_stores_test.dart`, 6 tests: seeding, refs, disposal at teardown, `dispose: false`.

## Results (copy of the fresh tree)
- `flutter analyze`: clean in flutter_lucia, lucia_test, lucia_net and lucia_router. The lucia package has 1 `unawaited_futures` info in `test/notify_path_test.dart:332`. It was already there in the base and is not from this patch.
- Tests:
  - lucia: 301 passed, 22 skipped.
  - lucia_test: 37 passed.
  - flutter_lucia: 83 passed, 2 skipped, including docs_test.
  - lucia_router: 50 passed.
  - lucia_lint (`dart test`): 23 passed.
  - lucia_net: 67 passed, 2 failed. "cancel aborts the real connection" and "timeout on a real connection" in `http_transport_test.dart` fail the same way in the unpatched base. lucia_net is not touched by this patch.
- Comparison copy (`lucia-comparison`, using the patched packages): `test/testability/lucia_test.dart`, 6/6 passed, analyze clean.

## Seeded-cart test length (testWidgets line through `});`)
| Library | Lines | How |
|---|---|---|
| **Lucia** | **10** | `tester.pumpWithStores(app(LuciaShop(FakeApi())), stores: [cart])`, cart seeded before the first frame, screen unchanged |
| GetX | 11 | `Get.put(...)` before pump |
| Riverpod | 18 | outer `ProviderScope(overrides: [...])`, plus an extra API override because of nesting |

## Lookup cost with no overrides (microbench, `flutter test` JIT)
The load average was 28–83 because other agents were running, so single runs were noisy. Medians of 6 alternating runs:

| Benchmark | base | patched |
|---|---|---|
| `context.of<A>()`, 3 levels up | 211.6 ns | 212.8 ns |
| `context.of<C>()`, nearest | 60.9 ns | 59.3 ns |
| `StoreRef.of(context)` | 74.0 ns | 75.4 ns |
| Scope mount plus 2 creates | 577 µs | 522 µs |

All differences are within noise. The `context.of` hit path code is unchanged.
