# core_aot: bare-create and set rows (AOT) - no patch, rows not winnable honestly

Result: no code change is delivered (no core_aot.patch). Evidence below. Bench: scratchpad/core_aot/bench_before/bin/b.dart
(AOT `dart compile exe`, separate process per library/workload, 30 runs + 0.7 s warm-up, min of 60 rounds, min of 5 processes;
cyc.sh also reads CPU instruction/cycle counters, immune to load).

## Numbers (unmodified Lucia, min of 5 processes, ns/op)
create: ChangeNotifier subclass 4.23 | ValueNotifier 5.25 | Lucia Cell 5.61
set (set + read state): ChangeNotifier subclass 4.25 | ValueNotifier 5.84 | Lucia Cell 5.84
Counters (instr / cycles per op): create CN 89/16.6, VN 113/21.0, Lucia 109/21-22; set CN 106/16.1, VN 133/22.0, Lucia 113/22.1.
(Absolute ns are higher than the earlier 4.21/3.88 run; machine state differs. The ordering is the same.)

## Create
- Disassembly: `new Cell` is a tail call to `stub AllocateObjectParameterized`; `new CounterModel` goes to `stub AllocateObject`.
  The parameterized stub does a 4-load dependent chain through the class table to find the type-arguments slot, then stores the
  type vector. A non-generic subclass of Store<int> (IntStore) uses the same parameterized stub (21.1 cycles).
- Layout experiment (no Lucia code): empty generic classes with 4/5/6 fields cost 3.17/3.20/3.29 ns, non-generic 2.98/2.94/2.85.
  So generic allocation costs about 0.3 ns and object size (48 vs 64 B) does not matter.
- Lucia constructor work is already small: allocation, `_bits = 0`, one `_createHook` test (`_devToolsHook` is compiled out in
  product builds; the persist/undo/label checks are folded away for Cell). Upper bound of removing the hook test: -3 instr,
  about 1-2 cycles (build-to-build noise is about 1 cycle), and it cannot be removed: observers must hear onCreate and the first
  store sets up reporting. Even then Lucia (about 20 cycles) stays above the non-generic ChangeNotifier (16.6) and level with
  ValueNotifier, because the generic floor is paid by every generic class.
- Conclusion: cannot beat a non-generic ChangeNotifier subclass; Lucia is within noise of Flutter's generic ValueNotifier.

## Set
- The earlier "tie" does not reproduce with the equality-checking comparison: Lucia is level with ValueNotifier
  (both do `if (_value == v) return;`) and slower than `value = v; notifyListeners();`, which skips the equality check.
- Removal experiments (upper bounds, each changes behaviour so none can ship): equality check -13 instr / -3 cycles;
  global `_clock.now++` (late-final check + RMW) -9 instr / -1 cycle; saving `_current` in `_callListener`: no change;
  top-level int clock instead of the instance field: +1 cycle (worse).
  Equality (FR-02) and the clock (Derived fast path) are required, so the remaining slack is about 1 cycle, below build noise.
- Conclusion: set is a loss to a no-equality ChangeNotifier and a tie with ValueNotifier; not winnable without dropping a feature.

## 2026-12-19 coreperf pass: 48-byte stores (applied in packages/lucia)
Change: `_Base` keeps `_bits`, `_listener`, `_link` (null | the one `_Dep` | a `_Many` holder); `_StoreCore` keeps `_value`.
`_observer`, `_many` and `_extras` are gone from the object: the lone observer sits in `_link`, and lists plus store extras
sit in `_Many` (created on first need). A Cell is now header + type args + 4 fields = 48 B (was 64). The notify fast path
for "one listener, nothing else" checks one field, not two. `_notifyNow` no longer allocates a one-element list for a single listener or observer.
AOT microbench (min of 5 processes, ns/op, same session): create Lucia 5.31 -> 4.81 (ChangeNotifier subclass 4.26, ValueNotifier 5.43);
set 5.93 -> 5.93 (CN 4.32, VN 5.93); set-equal 2.42 -> 2.42 (CN with an == check 1.34, VN 2.69).
Counters: create 109 instr/21-22 cycles -> 98.7/18.2 (CN 89/16.9).
Scale (10,000 holders, JIT flutter test, medians of 3, same session): memory/holder 64.4 -> 48.4 B, create 11.4 -> 9.9 ns,
change_one 15.5 -> 9.5 ns, change_all 12.1 -> 12.1 ns, dispose 12.0 -> 8.5 ns. The machine was loaded, so compare ratios, not absolute values.
Set upper bounds (counter cycles, each experiment removes a required feature): base 22.1; no clock 21.0; no version bump 22.0;
no equality (FR-02) 19.0; no tracked read 21.9. Even with no equality and no clock, Lucia stays above the no-equality
ChangeNotifier (16.7), so set cannot beat it while FR-02 holds. Create: still about 0.5 ns above the non-generic subclass.
The remaining cost is the generic allocation stub (4 dependent loads + the type-vector store), boxing the value into a generic `T` field,
the `_createHook` test (about 0.3 ns, needed for onCreate) and the `_bits = 0` store.

## 2026-12-19 metal pass: AOT create/set taken apart at the instruction level. Nothing shipped, and the floor is proven
Tools: `~/Desktop/Lucia/benchmarks/comparison/metal` (`bin/b.dart` bench; `tool/build.sh <variant>` builds AOT exe + `gen_snapshot --snapshot-kind=app-aot-assembly`
and writes the hot functions to `out/<v>.dis`; `tool/bench.sh` runs interleaved per-process rounds plus CPU counters via `/usr/bin/time -l`;
`variants/<v>/lib` = edited copies of packages/lucia/lib). All numbers come from the second Mac (`run.sh --bench`, Dart 3.14.3), 5–7 interleaved rounds, minimum ns/op; CN binaries rebuilt in every variant act as the noise check (CN stayed at 5.01 every time).

### Set loop, instruction by instruction (base, `setCell` vs `setCN`, ARM64)
Lucia's inlined `Cell<int>.set` + `state` read does the following every iteration:
- `_slowSet` (2 dependent loads + tbz), then `_bits & 15` (load + tst + b.eq): 6 instr
- FR-02 `previous is int` on the generic `T _value`: class id (Smi tag test, header load, ubfx), range check, unbox, compare: 14 instr, 3 taken branches
- box `i` back into the generic slot (adds/b.vc), store, write-barrier Smi test: 4 instr
- `_bits += 16`: 3; `_clock.now++`: lazy-final sentinel check (3 loads, cmp, taken b.ne) + RMW: 8 instr
- notify dispatch (`_link`, `_listener` null tests) and `bl _callListener` (it holds a try/catch, so the VM never inlines it: frame, stack check, `_current` save, closure call): ~26 instr
- the tracked read: `_current` load + null test + skip branch: 5 instr
ChangeNotifier subclass: one unboxed `stur` of the int and `bl notifyListeners` (frame, `_count`, depth++/--, list load, bounds check, null test, closure call, try/catch): about 60 instr in notify, but no equality, no boxing, no gate and no clock.
There is no covariance (parameter type) check on the inlined `set(T)`: the call site is exact (`Cell<int>`), so the VM uses the unchecked entry. (Lead 3 is moot on AOT.)
Create: Lucia's inline code is shorter than CN's (it boxes `i`, then `bl new Cell`, 2 stores and the `_createHook` tbnz, against CN's 4 zero stores, a lazy `_emptyListeners` check and 2 stores). The difference is the allocation stub: a generic class
needs `AllocateObjectParameterized` (it reads the type-arguments offset through the class table and stores the vector), and a non-generic subclass of `Cell<int>` still pays for it. No Dart-level code can remove that.

### Attribution: one feature removed per variant (set + read, ns/op min, CPU counters per op)
| variant (what is removed) | ns | instr | cycles |
|---|---|---|---|
| base (current) | 6.75 | 111 | 23.1 |
| strip (no slow gate, no equality, no clock) | **4.99** | 82 | **17.05** |
| ChangeNotifier subclass | **5.01** | 106 | **17.2** |
| CN with an `==` check (typed int field) | 5.00 | 110 | 17.1 |
| ValueNotifier<int> (generic, with `==`) | 6.46 | 133 | 22.1 |
| noeq (FR-02 removed) | 5.87 | 98 | 20.1 |
| notry (listener called with no try/catch: no error isolation) | 5.87 | 94 | 20.5 |
| noclk (change clock removed) | 6.46 | 102 | 22.1 |
| noslow (`_slowSet` test removed) | 6.46 | 108 | 22.0 |
| nosave (`_current` not saved for the catch) | 6.56 | 108 | ~23 (noisy) |
| gate (`_slowSet` + clock merged into one static Smi) | 6.75 | 111 | 23.1 |
| noint (`vm:unsafe:no-interrupts` on `_callListener`) | 6.75 | 108 | 23.2 |
| lay (fast path as fall-through block) | 6.75 | 110 | 23.1 |

### What this proves
- Without its features, Lucia's structure (one listener field, a direct guarded call) costs exactly what ChangeNotifier costs (strip 17.05 against 17.2 cycles). The whole gap is the features.
- FR-02 equality alone costs 0.9 ns, because `T _value` is a boxed generic slot (class-id test + unbox). CN's `==` is free only because its field is a typed, unboxed `int`, and ValueNotifier (generic) pays the same cost as Lucia.
  Even with equality free (noeq, 5.87) Lucia stays 0.86 ns above CN, so no other way of writing the equality check can win the row.
- Listener error isolation costs 0.9 ns (one non-inlinable frame). CN pays for the same frame inside `notifyListeners`, so this is not extra; dropping it is not allowed.
- Clock 0.3 ns, slow gate 0.3 ns, `_current` save ≤0.2 ns. Together ≤0.8 ns, below the 1.74 ns gap. Merging the gate and clock (lead 4) gave nothing (the boxed static int costs back what the merge saves), and so did loop-interrupt removal and block layout.
  A lazy clock (lead 2) cannot gain in this bench or in any app that has a Derived, because the flag would be set.
- Create: the remaining 0.15–0.35 ns is the parameterized allocation stub that every generic class pays (ValueNotifier included).
Conclusion: on AOT, a hand-written, non-generic ChangeNotifier subclass with no equality check is a floor that a generic store with FR-02, error isolation and tracking cannot pass. The rows stay a loss of about 1.7 ns (set) and about 0.2–0.4 ns (create); Lucia ties or beats ValueNotifier. No code change shipped (every candidate was neutral or removed a required behaviour).

### Side finding (web harness)
The web variants that "hung" (wv5, wv6, wg*, jg*) were not broken: they compile (verified on the remote). They were built only on the remote under
`lucia-scale/web/out/`, which the mirror's `--delete-after` wipes whenever another agent's run.sh syncs, so the page 404'd until the watchdog fired.
The variants that worked (wv0–wv4) also existed on the work Mac. Fixed in `lucia-scale/web/metal_web.sh`: it builds into `$TMPDIR` on the remote. `snapshot/lucia/lib`
was refreshed from packages/lucia (old copy: lucia-backups-2026-12-19/web_snapshot_lib.pre_metal) with an inert `-DMV=n` switch in `_notifyUnbatched`
(1 direct call, 2 never-inline guarded call, 3/4 inline try) for the wasm owner. The wasm measurement was not run (queue congestion; ownership moved).

### Follow-up: `_IntCell` on AOT plus ChangeNotifier-style dispatch. Not a win, shown by the assembly
Variants `ic1` (the existing wasm `_IntCell` enabled on the VM) and `ic2` (the same, but reads return `_dirty ? _iv : _value` with no re-boxing) are in `metal/variants`.
Assembly of `setCell` for ic2 (local `gen_snapshot` app-aot-assembly dump, Dart 3.14.0):
- once `_IntCell` exists, a `Cell<int>` call site has two receiver classes, because TFA cannot fold the factory's `T == int`. The loop compares the class id (`cmp x4, #0x107`) on every iteration.
  The `Cell` branch is the old inlined path. The `_IntCell` branch, the one this bench takes, re-boxes the int (`adds x0,x4,x4`) and makes a **dispatch-table call**
  (`ldr x30,[x21,x30,lsl #3]; blr x30`) to an out-of-line `_IntCell.set`, which then calls `_callListener`. That is two frames plus a boxing per set, against one frame for CN.
  The `state` read is split the same way. This costs more than the generic-slot equality it removes (0.9 ns at most).
- Dispatch with one try around the whole listener loop changes nothing for a single listener: that path already makes exactly one guarded call per notify (CN's structure).
- It would also add `_IntCell` code to every AOT binary (size).
Remote cycles for ic1/ic2 were not measured: the bench queue was 40 tickets deep (about 4 h), and runs give up after 30 min. The assembly alone rules the variant out.

### Follow-up 2 (owner order: win without dropping anything). Two real instruction cuts found, timing still queued
Assembly comes from local `gen_snapshot` app-aot-assembly dumps (`scratchpad/lasm.sh <variant>`); the variants are in `metal/variants`.
- **`eqsw`: equality with the test order swapped**, `if (value is int && previous is int)` instead of `previous is int && value is int`. The semantics are identical (two side-effect-free type tests).
  With `value is int` first, the VM trusts `previous`'s static type (`int`, from the exact `Cell<int>` receiver). It drops the class-id test and emits the boxed fast compare:
  `adds (box) ; cmp prev,new ; b.eq ; and ; tbz (either Smi -> unequal)`. The Mint-vs-Mint value compare stays on the cold path.
  The equality block shrinks from 14 instructions with 3 taken branches to 6 with 2, and the box is shared with the store.
- **`best` = eqsw + `_slowSet` moved into the clock object** (`bool get _slowSet => _changeClock.slow`). Set now runs one lazy-init check for both the gate and the clock,
  no longer reloads `_changeClock`, and the compiler keeps `_bits` in a register across the fast path. That is another 3 loads and 1 branch fewer.
  Risk to check before shipping: on dart2js and dart2wasm, `_slowSet` becomes a lazy-static read (a getter call on JS), which every fast path pays. JS and wasm must be measured.
- Ruled out by the assembly: `identical(previous, value)` first (eqid) compiles to a call to the `IdenticalWithNumberCheck` stub. `value == previous` (eqv) compiles to an out-of-line `bl int.==`. Both are worse.
- Try/catch: strip (17.05 cycles) kept the try, so CN's try is not free; both pay one guarded frame. `_callListener`'s frame is about 17 instructions against about 60 in `notifyListeners`.
  The only removable piece is the `_current` save (3 instructions). It is needed to stop the unwind at the caller's tracker.
- Create: the generic stub costs 6 more instructions than `AllocateObject` (class-table chain `ldr [x26,#0x6d8]` -> `[..,#0x18]` -> `[.., cid]` -> `ldursw [.., #0x87]` plus the type-vector store). The 48-byte object saves one null-fill loop iteration
  against CN's 64 bytes. Lucia's inline create is 9 instructions (box 2, type args, bl, 2 stores, hook test 3), and only the hook test is not strictly needed. It feeds onCreate, so it stays. No layout reaches below CN.
- Timing: one batched `--bench` run (base, eqsw, best x set/create/append, plus CN and VN, 7 rounds, counters) is queued as ticket 179, 23 tickets back. Its result lands in
  `~/Desktop/Lucia/tools/remote/results/*_lucia-comparison_metal_*/output.log`.
  Expected from the attribution: eqsw takes back part of the 0.9 ns equality cost, best a little more, so set moves from 6.75 toward about 6.0 ns. CN is 5.01, so this is not expected to win the row.
