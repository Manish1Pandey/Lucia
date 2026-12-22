<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">How Lucia is developed and measured</h1>

<p align="center"><b>The rules that keep Lucia's numbers honest and its API stable.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Internal-5A6270?style=flat" alt="Internal"> <img src="https://img.shields.io/badge/read-4%20min-1C3C3C" alt="4 min read"></p>

---

**Contents**

- [Library rules](#library-rules)
- [Measuring](#measuring)
- [Working with several people or agents](#working-with-several-people-or-agents)
- [Devices](#devices)
- [Lessons](#lessons)
- [Badges](#badges)

The rules that keep Lucia's numbers honest and its API stable, and the
lessons that cost time to learn. Read this before changing library code
or a benchmark.

## Library rules

- **No third-party dependencies.** Only the Dart and Flutter SDKs and
  Dart-team packages. `lucia_lint` uses the analyzer as a dev-only tool.
- **No public API change.** Every public name, type, signature and
  behaviour stays. New API is added, never swapped in. `ListCell` stays a
  real `List`.
- **Behaviour that never changes:** setting the same value notifies nobody
  (FR-02); one listener that throws never stops the others.
- Private names in the core part library can shadow base members: keep
  `packages/lucia/test/private_shadowing_test.dart` passing and add new
  private names to `_luciaNames` in `naming.dart`.

## Measuring

- **Fair contenders.** Each rival is written the way its own docs show. A
  win made by weakening a rival, or by writing Lucia's side in a way its
  docs would not, does not count. When a rival does less work than Lucia
  (no same-value check, for example), measure it both ways.
- **A win is a win only when the ranges are apart:** Lucia's slowest run
  beats the best rival's fastest, on both machines. Otherwise it is a tie.
  Keep the old numbers after `EARLIER:` when a row changes.
- **Interleave.** Run contenders in rotating order, several rounds, in one
  process or one session. Report min, median and max.
- **Change a method for everyone or no one.** If a bench loop hides the
  libraries behind its own cost, change it for every contender and say so
  in the row.
- **Never trade one row for another.** Before keeping a library change,
  re-run the core gate: the AOT/VM rows (2-10), the JS/wasm rows (20-26)
  and app size (web JS, gzip, AOT). App size of an app that does not use a
  new feature must stay byte-identical.

## Working with several people or agents

- One owner per hot file (the core set/notify path, `tracking.dart`,
  `derived.dart`). Others send that owner a diff with evidence.
- A shared board: post what you intend to change before editing, what you
  queued on a shared machine, and what you found and finished.
- Lock a file before editing it (`mkdir` a lock folder, re-read, edit,
  remove the lock), and back it up first.
- Freeze library changes before the final pass; after it, only re-measure.

## Devices

- Pass `-d <device>` to every `flutter run`, `flutter test
  integration_test/...` and `flutter drive`. Without it Flutter picks any
  attached phone.
- Never tap or swipe a person's phone from a script outside the test app.
- Keep the phone awake during a run (`adb shell svc power stayon usb`) and
  turn that off afterwards.
- A long benchmark on the UI thread is killed by Android as "not
  responding": yield between steps (outside the timed part).
- Some phones ask before every USB install ("Verify apps over USB");
  someone has to allow it, or turn that check off.
- iPadOS ignores forced rotation for apps that support multitasking: skip
  the rotation step on an iPad.
- A server on the Mac's loopback is reached from a USB phone with
  `adb reverse tcp:<port> tcp:<port>`.

## Lessons

1. Read every file a script will publish or overwrite before running it.
2. `rsync --delete` into a folder whose layout you did not check can wipe
   someone else's work: list the target first.
3. In zsh a variable holding `adb -s ID` is not split into words: use a
   function or an array.
4. Timing tests must not assume the CPU is free: compare against a plain
   timer measured at the same time, at the fastest sample.
5. On the web, `DateTime.now()` ticks in whole milliseconds: time short
   intervals with a `Stopwatch`.
6. JavaScript bit operations are 32-bit: keep bit buffers under 32 bits.
7. Flutter widget tests run on simulated time: timers that compare against
   the wall clock never expire there. Count timer ticks instead.
8. Flutter's test binding answers every `dart:io` HTTP request with 400:
   set `HttpOverrides.global = null` in a test that needs a real server.
9. Two runs of the same suite at once must not share a fixed scratch
   folder: add the process id to its name.


## Badges

The version, test and scorecard badges in the READMEs are kept true by
`tools/update_badges.py`. Run it with `--run` after adding tests, changing
a version or updating the scorecard count; `--check` changes nothing and
exits 1 when a badge is out of date.

---

**Where next:** [Scorecard](../SCORECARD_DRAFT.md) · [Start](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
