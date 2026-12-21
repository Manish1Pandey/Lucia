# web_traces_retry_when

Apply from `~/Desktop/Lucia`: `patch -p1 < patches/web_traces_retry_when.patch`
(dry-run was clean against the live tree on 2026-12-19; 14 files, WORKLIST.md not touched).

## 1. Method names from Safari and Firefox traces (`naming.dart`)

New formats read by `_callerNameIn`:

| Build | Safari (WebKit) | Firefox |
|---|---|---|
| dart2js | `plus$0@http://…/main.dart.js:9:5`: bare function name, no class; `@url` anonymous; `forEach@[native code]` | same `name@url:line:col` shape; anonymous = `zip/<@…`; `async*name@…` = from before an await |
| dart2wasm | `Counter.plus@M:wasm-function[714]` (older: `<?>.wasm-function[name]@[wasm code]`) | `name@http://…wasm:wasm-function[N]:0x…` |
| dartdevc | source-mapped (existing format); most members print `<fn>`, tail calls drop frames | not captured |

How a class-less dart2js frame is classified (`_bareMethod`): Lucia top-level names → skip; `call$N` /
`$call$body$…` → a closure (owner unknown: next frame counts only if it is Lucia's, e.g. `batch`);
`Type_member` → static; no `$` → top-level function (no name); `Type$named` → `<init>`; otherwise
`_jsName` and skip when it is a member of the changed store's class. For Lucia's final store classes
(ListCell, SetCell, MapCell + `_InPlace`/`_InPlaceUpdate`, Cell, Mutation, AsyncCell) every declared
member is listed in new const sets; `web_naming_names_test` now also checks those sets against the
sources (a new member there fails the test until it is added).

Other changes:
- `_selfFrame` also accepts `_methodName` / `_nameNow` (the only callers of `_callerName`): dart2wasm in
  Safari drops the trace's top frames, `_callerName`'s among them.
- dart2wasm: `closure wrapper … trampoline` is now `_resumed` (owner unknown) instead of `_skip`;
  suffixes ` (body)`, ` (checked entry)`, ` tear-off trampoline`, ` dynamic call entry`, ` implicit
  getter/setter` are stripped (list taken from the strings in Flutter 3.50.1's `dart2wasm_product.snapshot`).
  `M.Counter.plus tear-off trampoline` used to come out as `plus tear-off trampoline`.
- `_jsMethod` split into `_jsMethod` (V8) / `_wasmMethod` / `_typedMethod` (unchanged V8 dart2js logic) /
  `_bareMethod` / `_afterAsyncBody`; all registered in `_luciaNames`. `_asyncMembers` gains `_retries`.

### Where the sample traces come from (no hand-written formats)

Safari: recorded for real on this Mac, Safari 27.2 (WebKit 605.1.15), Dart 3.12 / Flutter 3.50.1.
`safaridriver` needs `--enable` (admin), so instead: a copy of Lucia whose `_callerName` also stored each
trace, a small app making store changes (plus, setter, getter, closure, batch, update, static, named
constructor, resumed async, top-level, AsyncStore.load start/resume, ListCell.add, a native
`Array.prototype.forEach` callback), opened with `open -a Safari` from a local server that received the
traces by POST. Builds: `dart compile js -O1`, `-O2` (minified), `dart compile wasm -O1 --no-strip-wasm`,
`flutter run -d web-server` (dartdevc). Strings are pasted verbatim into
`test/web_naming_safari_firefox_test.dart`; only the scratch checkout path in dart2wasm closure names is
shortened to `file:///app/`, and traces are cut after the frames that matter.

Firefox: not installed, so nothing was recorded. The shapes used are copied from package:stack_trace
1.12.2's tests (`test/frame_test.dart`, `test/trace_test.dart`, which record real Firefox traces):
`zip/<@https://example.com/stuff.js:0`, `.convertDartClosureToJS/$function</<@…`, `Foo._bar@…`,
`async*action@…`, `main tear-off trampoline@http://localhost:8080/test.wasm:wasm-function[794]:0x14387`.
Firefox dart2js frames are taken to carry the same bare names as Safari's because dart2js emits
shorthand methods (`plus$0() {…}`), whose own name every engine prints; this is stated in the test file.
A real Firefox run is still worth doing once it is installed.

Known limits (documented in naming.dart): Safari dartdevc names few methods (`<fn>` + proper tail calls);
a class-less app method named exactly like a member of a Lucia final store class it changes (e.g. `add`
on a ListCell) is skipped.

## 2. `RetryPolicy.when` (core) and lucia_net

- `RetryPolicy({times, delay, when})`, `final bool Function(Object error)? when`. `AsyncStore.load`
  (so `AsyncCell.load/loadDebounced/reload`) retries only when `when` returns true; null = every
  error (unchanged). If `when` throws, its error goes to the observer and the failure is not retried.
  No other retry exists in core (tasks have none).
- lucia_net: `Net.retryWhen` and the `RetryWhen` typedef (exported) are removed. `Net` uses
  `retry.when ?? Net.defaultRetryWhen`. `Net.defaultRetryWhen` is now `bool Function(Object error)`
  (idempotent `error.method`; offline, timeout, 429/502/503/504), so it can be passed as or combined in
  `when`. A `when` replaces the default rule including the method check. A throwing `when` is logged
  at error level and the call fails with its NetError.
- Docs: doc/network.md (text + example), doc/guide.md (one paragraph), SPEC.md FR-24 and FR-51,
  lucia_net README bullet, both CHANGELOGs.

## Verification (copy at /private/tmp/claude-502/s/987936340861/scratchpad/web_retry_copy)

- lucia: VM 410 passed; chrome 396 passed; chrome --wasm 396 passed.
- lucia_net: VM 75 passed; chrome 68 passed.
- flutter_lucia (incl. docs_test) 98, lucia_test 37, lucia_router 76, lucia_paths 34: passed.
- lucia_lint `dart test`: 23 passed.
- `flutter analyze` (workspace root): no issues.
- New Safari/Firefox tests: 14 of 22 fail against the old naming.dart.
