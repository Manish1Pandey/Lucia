# core_speed2.patch: smaller, faster-to-create stores

Applies to the live tree with `cd ~/Desktop/Lucia && patch -p1 < patches/core_speed2.patch`
Rebased onto the live tree after web_traces_retry_when.patch, devtools_zero_cost.patch and
net_speed.patch. `patch -p1 --dry-run` is clean on that tree. Pure Dart, no new
dependencies, and `devtools.dart` is untouched (the constructor keeps its
`label`/`_devToolsHook` lines as they are).

## What changes (core only: readable, store, observer, collections, derived, naming)

1. **One field for version + flags.** `_Base._version` and `_Base._flags` become one
   `int _bits`: the low 3 bits are the flags (disposed / persist / undo), and each change
   adds 8. `_version` is a getter, `_bits - (_bits & 7)`. It uses arithmetic, not `>>`,
   because web numbers keep 53 bits that way, where bit operations keep only 32. Flags are
   added once each, never or-ed, for the same reason.
2. **One field for both listener lists.** `_listenerList` and `_observerList` move into one
   `_Many` holder. The holder is allocated only when a source gets its second listener or
   its second observer. The single listener and the single observer stay in their fields,
   as before. The fast notify path keeps the same order and the same snapshot rules.
3. **Lucia store = 64 bytes** (was 80). A store with one listener is still one object.
   A `ChangeNotifier` with one listener is 96 B, a `ValueNotifier` 112 B.
4. **Inlined store constructor.** `_StoreCore`'s constructor is `vm:prefer-inline`. The two
   tests for rare work (the first store's reporting setup, and observers' `onCreate`) are
   folded into one flag, `_createHook`, and that work runs out of line in
   `_storeCreated`. The inlined allocation also lets the compiler drop the write barrier on
   `_value`.
5. `_Base.dispose` is `vm:prefer-inline`.
6. `_Many` and `_storeCreated` are registered in `_luciaNames` (web_naming_names_test).
7. New test `test/listener_storage_test.dart` covers: lists created and dropped in any
   order, notify order, a listener added by an observer during a change, version counting
   across 10,000 changes and after dispose, and Undo flags. It passes on the old code too,
   so behaviour is unchanged.

**API changes: none.** Everything touched is private. Behaviour is unchanged.

## Results (rebased tree; base = live tree with devtools_zero_cost + net_speed)

The Mac was shared with other agents: load average 8–12 for the final runs. Base and
patched runs were interleaved.

### Exact heap per holder with one listener (VM service, after a full GC)
| | release path | debug |
|---|---|---|
| Lucia Cell / Store, base | 79.5 B | 79.5 B |
| **Lucia Cell / Store, patched** | **63.5 B** | **63.5 B** |
| ChangeNotifier | 95.5 B | 95.5 B |
| ValueNotifier | 111.5 B | 111.5 B |

### Comparison scale bench (tool/run_scale.py in a scratch copy, 3 processes per library, median)
| | memory B/holder | create ns | change_one | change_one_alone | change_all | dispose |
|---|---|---|---|---|---|---|
| Lucia base | 80.4 | 17.5 | 9.6 | 8.8 | 11.4 | 8.7 |
| **Lucia patched** | **64.4** | **13.1** | **8.4** | 9.2 | **10.6** | 9.0 |
| Provider (ChangeNotifier), patched run | 96.4 | 18.6 | 14.8 | 15.2 | 15.4 | 14.7 |
| GetX, patched run | 609.1 | 298.6 | 20.2 | 18.0 | 33.0 | 2893 |

Spread: Lucia create 12.2–13.3 (patched) vs 15.9–17.5 (base); memory identical in every
run. Load during the runs: 8.0–12.8 (patched) and 8.7–11.5 (base).

### AOT (`dart compile exe`), CPU counters (`/usr/bin/time -l`, reps=0 run subtracted), median of 3 interleaved rounds
| per op | Lucia base | Lucia patched | ChangeNotifier | ValueNotifier |
|---|---|---|---|---|
| create (no listener), instr / cyc | 102.5 / 24.3 | **79.7 / 18.1** | 72.3 / 15.9 | 84.8 / 19.0 |
| create + 1 listener, instr / cyc | 135.2 / 29.3 | **111.8 / 24.1** | 241.1 / 44.9 | 254.2 / 41.0 |
| set: Store vs CN subclass, instr / cyc | 74.5 / 14.65 | 78.4 / **14.49** | 97.4 / 13.64 | – |
| set: Cell vs ValueNotifier, instr / cyc | 88.7 / 18.0 | 92.6 / **17.8** | – | 133.6 / 20.8 |
| ListCell append vs CN + List, instr / cyc | 130.4 / 23.0 | 133.2 / **22.4** | 152.3 / 24.0 | – |
| dispose with listener (run minus refill), cyc | 8.7 | **5.7** | 8.9 | 5.9 |

### AOT wall time, ns/op, best of 5 interleaved rounds
| | base | patched | CN | VN |
|---|---|---|---|---|
| create Cell / Store | 5.79 / 5.50 | **4.21 / 4.21** | 3.88 | 4.17 |
| create + listener | 7.25 | **5.92** | 9.75 | 10.0 |
| set Store / Cell | 4.54 / 4.71 | 4.82 / 4.81 | 4.73–4.80 | 4.72–4.85 |
| ListCell append | 6.70 | 7.16 | 7.02 | – |
| dispose | 2.00 | **1.46** | 1.33 | 1.42 |

Wall-time rows within about 7% are process noise: ChangeNotifier's own rows move that
much between the two binaries, and its code is identical in both.

## Rows not won, and why
- **Bare create with no listener (AOT): 4.21 vs CN 3.88 ns.** `Cell<T>` and `Store<T>` are
  generic, so they allocate through the parameterized stub and carry a type-arguments
  slot. `ValueNotifier<T>` pays the same: 4.17 ns. A non-generic `ChangeNotifier`
  subclass does not. Once a listener is attached (every real use), Lucia is ~40% faster.
- **set (AOT): a tie with a ChangeNotifier subclass; a small win over ValueNotifier.**
  Counters: Store 14.49 cyc vs CN 13.64, and Cell 17.8 vs VN 20.8. Wall time (best of 5):
  4.82 vs 4.73–4.80 ns. Lucia runs about 20% fewer instructions than CN, but the stall
  pattern evens it out. `Cell.set` pays Dart's generic covariance check on `T`, as
  `ValueNotifier.value=` does. The ~4 extra instructions over base come from two things.
  One is `tst #7` on the shared flags field. The other is a `_many == null` test that
  base's `_observerList == null` also needs in any app with a `Derived`/`Watch`: the
  pure-Dart bench has no observers, so tree shaking removed base's test there. Cycles
  are unchanged. Two other ideas measured slower and were dropped: a static `int` clock,
  and the slow-set flag moved into the clock object. In the scale bench (debug JIT),
  Lucia's change rows beat Provider by ~40%.
- **create.ListCell (AOT):** +13 instructions from inlining, same cycles (32.0–32.7
  either way).
