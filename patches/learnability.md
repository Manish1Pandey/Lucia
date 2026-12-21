# learnability.patch

Apply from the repo root: `patch -p1 < patches/learnability.patch`. Made against
~/Desktop/Lucia as of 2026-12-19 06:32; a dry run on the live tree applies cleanly
with no fuzz. No dependency or pubspec change.

## The bug (found by the learnability rerun)

Under `flutter test` (and in any run where changes are not reported: level above
`trace`, no observer, no transition log) a store error that a `Mutation`, an
`AsyncStore.load` or a task helper reports **after an `await`** was logged under the
wrong method name:

```
ERROR [Mutation<void>] _registerCallback failed Exception: offline   (testWidgets)
ERROR [Mutation<void>] <unknown> failed Exception: offline           (plain test)
ERROR [Checkout] _matchFuture failed ...                             (restartable/debounced)
```

The todo app's method is `runSync`. Two causes:

1. `_nameNow()` reads no name while changes are not reported (to stay cheap), so the
   error path fell back to reading the stack at error time. After an `await` that
   stack no longer shows the caller.
2. On the VM, `_vmMethod` did not skip `package:stack_trace/` frames (the
   `Chain.capture` zone `flutter test` uses), so `StackZoneSpecification._registerCallback`
   was taken as the method. `_mappedMethod` (web) already skipped them.

## The fix

- `_StoreCore._traceNow()`: when `_nameNow()` gives no name, keep the call's
  `StackTrace` (about 0.4-1.2 us on the VM, measured; not parsed). `_nameFrom(name, trace)`
  parses it only when an error is actually reported (about 6-24 us, once per error).
- Used by `Mutation.run`, `AsyncStore.load` (and its `RetryPolicy.when` error path) and
  the task helpers (`droppable`, `restartable`, `sequential`, `debounced`, `throttled`,
  via `_Run.trace` in `_execute`). The success path and `set()` are unchanged; when
  changes are reported, nothing new is captured.
- `_vmMethod` skips `package:stack_trace/` frames.
- `_traceNow` added to `_selfFrame` and to `_storeMembers` (web frame sets).
- New `packages/lucia/test/v10_error_names_test.dart` (5 tests). On the live tree all 5
  fail (`<unknown>`, `_matchFuture`, `_registerCallback`); with the patch all pass.

After: `ERROR [Mutation<void>] runSync failed Exception: offline`.

Limits: Safari wasm drops a trace's top frames; there `_traceNow`'s own frame may be
missing and the name falls back to `<unknown>` (never a wrong name). Release builds
with `captureMethodNames` off capture nothing, as before.

## Verified in a private copy

`dart analyze` clean. lucia 429 -> 434 VM, chrome 417, wasm 417; flutter_lucia 98,
lucia_test 37, lucia_net 82, lucia_router 76, lucia_paths 34, lucia_lint 23,
devtools_extension 67: all pass.
