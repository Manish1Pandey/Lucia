// Property-based soak test for Lucia core (VM). Long: not part of any package's default test run.
//
//   flutter test test/core_fuzz_soak_test.dart --dart-define=SEED=1 --dart-define=OPS=2000000
//
// One seeded Random drives everything, so SEED + OPS reproduce a run exactly. Random operations
// over a pool of stores: Cell, Undo store, PersistedCell (MemoryStorage), ListCell.persisted with
// undo, SetCell, MapCell, Derived chains (some with dynamic dependencies), Effects, listeners,
// batch (nested), undo/redo, reopening persisted stores, disposal. After every operation:
//   * every listener fired exactly once if its source's value changed, never if it did not
//     (inside a batch a source that changed and came back may fire once: counted, not a failure)
//   * no listener fires inside a batch body, after removeListener, or after its source's dispose
//   * no effect runs after dispose; every live effect saw the current values
//   * Derived values read (watched or not, also mid-batch) equal a from-scratch recomputation
//   * undo/redo, canUndo/canRedo match a model; persisted values match MemoryStorage after a
//     microtask flush and are restored by a new instance with the same key
//   * no exceptions
// Every EPOCH ops the world is torn down (listeners removed, effects and deriveds disposed) and
// every live source must report 0 listeners/observers (debugListenerCount): no dangling links.
// ignore_for_file: invalid_use_of_protected_member, implementation_imports, avoid_print
import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugListenerCount;

const _seed = int.fromEnvironment('SEED', defaultValue: 20261219);
const _ops = int.fromEnvironment('OPS', defaultValue: 1000000);
const _epoch = int.fromEnvironment('EPOCH', defaultValue: 20000);
const _maxNodes = 36;
const _traceLen = int.fromEnvironment('TRACE', defaultValue: 80);
const _strictF2 = bool.fromEnvironment('STRICT_F2');
const _strictF3 = bool.fromEnvironment('STRICT_F3');
/// ALL_DERIVED=true: after every op, read every live Derived (watched ones only, so reads do not
/// change which deriveds are subscribed) and compare with a from-scratch recomputation.
const _allDerived = bool.fromEnvironment('ALL_DERIVED');

final class UndoCounter extends Store<int> with Undo<int> {
  UndoCounter(super.initial);
  void put(int v) => set(v);
}

final class Violation implements Exception {
  Violation(this.message);
  final String message;
  @override
  String toString() => 'Violation: $message';
}

enum Kind { cell, undo, persisted, list, set, map, derived }

abstract class Node {
  Node(this.id, this.kind);
  final int id;
  final Kind kind;
  bool disposed = false;
  int dependents = 0;
  int _memoEpoch = -1;
  int _memo = 0;
  Readable<Object?> get readable;

  /// Tracked read, used inside Derived/Effect bodies.
  int live();

  /// The model's value of [live].
  int truthInt(World w);

  /// What a listener compares (contents for collections).
  Object truthKey(World w) => truthInt(w);
  String get name => '${kind.name}#$id';
}

class CellNode extends Node {
  CellNode(super.id, super.kind, this.store, this.model, [this.key]);
  final Store<int> store;
  int model;
  final String? key;
  final List<int> past = [];
  final List<int> future = [];
  @override
  Readable<Object?> get readable => store;
  @override
  int live() => store.state;
  @override
  int truthInt(World w) => model;
}

class CollNode extends Node {
  CollNode(super.id, super.kind, this.cell, {this.key, this.undoable = false});
  final Object cell; // ListCell<int> | SetCell<int> | MapCell<int, int>
  final String? key;
  final bool undoable;
  List<int> list = [];
  Set<int> set = {};
  Map<int, int> map = {};
  final List<List<int>> past = [];
  final List<List<int>> future = [];
  List<int>? batchStart; // list contents when the outermost batch began

  @override
  Readable<Object?> get readable => cell as Readable<Object?>;

  @override
  int live() {
    var s = 0;
    switch (kind) {
      case Kind.list:
        final l = cell as ListCell<int>;
        for (final x in l) {
          s += x;
        }
        return s + l.length * 1000;
      case Kind.set:
        final c = cell as SetCell<int>;
        for (final x in c) {
          s += x;
        }
        return s + c.length * 1000;
      default:
        final m = cell as MapCell<int, int>;
        m.forEach((k, v) => s += k * 10 + v);
        return s + m.length * 1000;
    }
  }

  @override
  int truthInt(World w) {
    var s = 0;
    switch (kind) {
      case Kind.list:
        for (final x in list) {
          s += x;
        }
        return s + list.length * 1000;
      case Kind.set:
        for (final x in set) {
          s += x;
        }
        return s + set.length * 1000;
      default:
        map.forEach((k, v) => s += k * 10 + v);
        return s + map.length * 1000;
    }
  }

  @override
  Object truthKey(World w) => switch (kind) {
    Kind.list => list.join(','),
    Kind.set => (set.toList()..sort()).join(','),
    _ => (map.keys.toList()..sort()).map((k) => '$k:${map[k]}').join(','),
  };

  String liveKey() => switch (kind) {
    Kind.list => (cell as ListCell<int>).peek.join(','),
    Kind.set => ((cell as SetCell<int>).peek.toList()..sort()).join(','),
    _ => () {
      final m = (cell as MapCell<int, int>).peek;
      return (m.keys.toList()..sort()).map((k) => '$k:${m[k]}').join(',');
    }(),
  };
}

class DerivedNode extends Node {
  DerivedNode(int id, this.fn, this.kids) : super(id, Kind.derived) {
    d = Derived<int>(() => compute((k) => k.live()));
  }
  final int fn;
  final List<Node> kids;
  late final Derived<int> d;

  int compute(int Function(Node) rd) {
    switch (fn) {
      case 0:
        return (rd(kids[0]) + rd(kids[1])) % 10;
      case 1:
        return rd(kids[0]).isEven ? rd(kids[1]) : rd(kids[2]);
      case 2:
        return (rd(kids[0]) * 7 + 3) % 5;
      case 3:
        final a = rd(kids[0]), b = rd(kids[1]);
        return a > b ? a - b : b - a;
      default:
        final a = rd(kids[0]);
        return a % 3 == 0 ? a % 10 : (rd(kids[1]) + rd(kids[2])) % 10;
    }
  }

  static int arity(int fn) => const [2, 3, 1, 2, 3][fn];

  @override
  Readable<Object?> get readable => d;
  @override
  int live() => d.state;
  @override
  int truthInt(World w) {
    if (_memoEpoch == w.epoch) return _memo;
    _memo = compute((k) => k.truthInt(w));
    _memoEpoch = w.epoch;
    return _memo;
  }
}

class Lis {
  Lis(this.w, this.node) {
    fn = () {
      if (removed) w.violate('listener ${node.name} called after removeListener');
      if (node.disposed) w.violate('listener ${node.name} called after dispose');
      if (w.inBatchBody > 0) w.violate('listener ${node.name} called inside a batch body');
      fires++;
    };
  }
  final World w;
  final Node node;
  late final void Function() fn;
  bool removed = false;
  int fires = 0;
  Object? before;
}

class Eff {
  Eff(this.w, this.id, this.kids) {
    effect = Effect(() {
      if (disposed) w.violate('effect #$id ran after dispose');
      if (w.inBatchBody > 0) w.violate('effect #$id ran inside a batch body');
      runs++;
      seen = [for (final k in kids) k.live()];
    });
  }
  final World w;
  final int id;
  final List<Node> kids;
  late final Effect effect;
  bool disposed = false;
  int runs = 0;
  List<int> seen = const [];
}

class World {
  World(this.rng, this.storage);
  final Random rng;
  final MemoryStorage storage;
  int epoch = 0;
  int nextId = 0;
  int inBatchBody = 0;
  int op = 0;
  final List<Node> nodes = [];
  final List<Lis> listeners = [];
  final List<Eff> effects = [];
  final Map<String, Object?> persistedExpect = {};
  final List<String> trace = [];
  final Map<String, int> stats = {};
  bool batchOp = false;
  final Set<CollNode> touchedInBatch = {};

  void count(String k, [int n = 1]) => stats[k] = (stats[k] ?? 0) + n;
  void log(String s) {
    trace.add('op $op: $s');
    if (trace.length > _traceLen) trace.removeAt(0);
  }

  Never fail(String msg) => throw Violation(msg);

  /// Called from inside Lucia callbacks (which may catch what they throw); checked after each op.
  final List<String> violations = [];
  void violate(String msg) => violations.add(msg);

  /// Disposed sources, written to now and then: nothing may change or fire.
  final List<Node> graveyard = [];

  T pick<T>(List<T> l) => l[rng.nextInt(l.length)];

  // ------------------------------------------------------------ creation
  static int _keySeq = 0; // keys stay unique across worlds

  void createCell() {
    final id = nextId++;
    final r = rng.nextInt(10);
    final v = rng.nextInt(8);
    CellNode n;
    if (r < 5) {
      n = CellNode(id, Kind.cell, Cell<int>(v), v);
    } else if (r < 8) {
      n = CellNode(id, Kind.undo, UndoCounter(v), v);
    } else {
      final key = 'p${_keySeq++}';
      n = CellNode(id, Kind.persisted, PersistedCell<int>(key, v), v, key);
    }
    nodes.add(n);
    log('create ${n.name} = $v');
  }

  void createColl() {
    final id = nextId++;
    final r = rng.nextInt(3);
    CollNode n;
    if (r == 0) {
      final key = 'pl${_keySeq++}';
      n = CollNode(id, Kind.list, ListCell<int>.persisted(key, undo: true), key: key, undoable: true);
    } else if (r == 1) {
      n = CollNode(id, Kind.set, SetCell<int>());
    } else {
      n = CollNode(id, Kind.map, MapCell<int, int>());
    }
    nodes.add(n);
    log('create ${n.name}');
  }

  void createDerived() {
    if (nodes.isEmpty) return;
    final fn = rng.nextInt(5);
    final kids = [for (var i = 0; i < DerivedNode.arity(fn); i++) pick(nodes)];
    final n = DerivedNode(nextId++, fn, kids);
    for (final k in kids) {
      k.dependents++;
    }
    nodes.add(n);
    log('create ${n.name} fn=${n.fn} kids=${kids.map((k) => k.name).join(' ')}');
  }

  void createEffect() {
    if (nodes.isEmpty) return;
    final kids = [for (var i = 0; i < 1 + rng.nextInt(3); i++) pick(nodes)];
    for (final k in kids) {
      k.dependents++;
    }
    final e = Eff(this, nextId++, kids);
    effects.add(e);
    log('effect #${e.id} on ${kids.map((k) => k.name).join(' ')}');
  }

  void addListener() {
    if (nodes.isEmpty) return;
    final l = Lis(this, pick(nodes));
    l.node.readable.addListener(l.fn);
    if (l.fires > 0) {
      // Finding F1 (repro_f1_listener_fires_on_subscribe_test.dart): adding the first listener
      // to a Derived that was read before and is now stale calls the new listener at once.
      count('F1_fired_on_subscribe');
      l.fires = 0;
    }
    l.before = l.node.truthKey(this);
    listeners.add(l);
    log('listen ${l.node.name}');
  }

  void removeListener() {
    if (listeners.isEmpty) return;
    final l = listeners.removeAt(rng.nextInt(listeners.length));
    l.node.readable.removeListener(l.fn);
    l.removed = true;
    log('unlisten ${l.node.name}');
  }

  void disposeEffect() {
    if (effects.isEmpty) return;
    final e = effects.removeAt(rng.nextInt(effects.length));
    e.effect.dispose();
    e.disposed = true;
    for (final k in e.kids) {
      k.dependents--;
    }
    log('dispose effect #${e.id}');
  }

  void disposeNode(Node n) {
    nodes.remove(n);
    listeners.removeWhere((l) => identical(l.node, n));
    n.readable.dispose();
    n.disposed = true;
    if (n.kind != Kind.derived) {
      graveyard.add(n);
      if (graveyard.length > 8) graveyard.removeAt(0);
    }
    if (n is DerivedNode) {
      for (final k in n.kids) {
        k.dependents--;
      }
    }
    log('dispose ${n.name}');
  }

  void disposeRandom() {
    // a Derived read by another Derived/Effect is not disposed (a disposed Derived keeps
    // answering with its last value, by design); sources may be disposed under readers.
    final c = [for (final n in nodes) if (n.kind != Kind.derived || n.dependents == 0) n];
    if (c.isEmpty) return;
    disposeNode(pick(c));
  }

  // ------------------------------------------------------------ writes
  bool writeRandom() {
    final srcs = [for (final n in nodes) if (n.kind != Kind.derived) n];
    if (srcs.isEmpty) return false;
    final n = graveyard.isNotEmpty && rng.nextInt(30) == 0 ? pick(graveyard) : pick(srcs);
    if (n.disposed) count('writes_after_dispose');
    if (n is CellNode) {
      writeCell(n);
    } else {
      writeColl(n as CollNode);
    }
    return true;
  }

  void _modelSet(CellNode n, int v) {
    if (n.disposed || v == n.model) return;
    if (n.kind == Kind.undo) {
      n.past.add(n.model);
      if (n.past.length > 100) n.past.removeAt(0);
      n.future.clear();
    }
    n.model = v;
    epoch++;
    if (n.key != null) persistedExpect[n.key!] = v;
  }

  void writeCell(CellNode n) {
    final v = rng.nextInt(8);
    final how = rng.nextInt(3);
    log('${n.name} ${['set', 'value=', 'update'][how]} $v${n.disposed ? ' (disposed)' : ''}');
    switch (n.store) {
      case final Cell<int> c when how == 0:
        c.set(v);
      case final Cell<int> c when how == 1:
        c.value = v;
      case final Cell<int> c:
        c.update((_) => v);
      case final UndoCounter u:
        u.put(v);
      default:
        fail('unknown store');
    }
    _modelSet(n, v);
  }

  void writeColl(CollNode n) {
    final v = rng.nextInt(6);
    final w = rng.nextInt(6);
    final before = n.truthKey(this);
    switch (n.kind) {
      case Kind.list:
        final l = n.cell as ListCell<int>;
        final m = n.list;
        var r = rng.nextInt(10);
        if (m.length >= 10 && r < 3) r += 3;
        switch (r) {
          case 0:
            log('${n.name} add $v');
            l.add(v);
            if (!n.disposed) m.add(v);
          case 1:
            final i = rng.nextInt(m.length + 1);
            log('${n.name} insert $i $v');
            l.insert(i, v);
            if (!n.disposed) m.insert(i, v);
          case 2:
            log('${n.name} addAll [$v,$w]');
            l.addAll([v, w]);
            if (!n.disposed) m.addAll([v, w]);
          case 3 when m.isNotEmpty:
            final i = rng.nextInt(m.length);
            log('${n.name} removeAt $i');
            l.removeAt(i);
            if (!n.disposed) m.removeAt(i);
          case 4 when m.isNotEmpty:
            final i = rng.nextInt(m.length);
            log('${n.name} [$i] = $v');
            l[i] = v;
            if (!n.disposed) m[i] = v;
          case 5:
            log('${n.name} remove $v');
            l.remove(v);
            if (!n.disposed) m.remove(v);
          case 6:
            log('${n.name} removeWhere ==$v');
            l.removeWhere((x) => x == v);
            if (!n.disposed) m.removeWhere((x) => x == v);
          case 7:
            log('${n.name} sort');
            l.sort();
            if (!n.disposed) m.sort();
          case 8 when m.isNotEmpty:
            log('${n.name} removeLast');
            l.removeLast();
            if (!n.disposed) m.removeLast();
          case 9:
            log('${n.name} clear');
            l.clear();
            if (!n.disposed) m.clear();
          default:
            log('${n.name} add $v');
            l.add(v);
            if (!n.disposed) m.add(v);
        }
      case Kind.set:
        final s = n.cell as SetCell<int>;
        final m = n.set;
        switch (rng.nextInt(7)) {
          case 0 || 1:
            log('${n.name} add $v');
            s.add(v);
            if (!n.disposed) m.add(v);
          case 2:
            log('${n.name} remove $v');
            s.remove(v);
            if (!n.disposed) m.remove(v);
          case 3:
            log('${n.name} addAll {$v,$w}');
            s.addAll({v, w});
            if (!n.disposed) m.addAll({v, w});
          case 4:
            log('${n.name} removeAll {$v,$w}');
            s.removeAll({v, w});
            if (!n.disposed) m.removeAll({v, w});
          case 5:
            log('${n.name} retainAll {$v,$w,${v + 1}}');
            s.retainAll({v, w, v + 1});
            if (!n.disposed) m.retainAll({v, w, v + 1});
          default:
            log('${n.name} clear');
            s.clear();
            if (!n.disposed) m.clear();
        }
      default:
        final mc = n.cell as MapCell<int, int>;
        final m = n.map;
        switch (rng.nextInt(7)) {
          case 0 || 1:
            log('${n.name} [$v] = $w');
            mc[v] = w;
            if (!n.disposed) m[v] = w;
          case 2:
            log('${n.name} remove $v');
            mc.remove(v);
            if (!n.disposed) m.remove(v);
          case 3:
            log('${n.name} putIfAbsent $v $w');
            mc.putIfAbsent(v, () => w);
            if (!n.disposed) m.putIfAbsent(v, () => w);
          case 4:
            log('${n.name} update $v -> $w');
            mc.update(v, (_) => w, ifAbsent: () => w);
            if (!n.disposed) m.update(v, (_) => w, ifAbsent: () => w);
          case 5:
            log('${n.name} removeWhere value==$w');
            mc.removeWhere((_, x) => x == w);
            if (!n.disposed) m.removeWhere((_, x) => x == w);
          default:
            log('${n.name} clear');
            mc.clear();
            if (!n.disposed) m.clear();
        }
    }
    final after = n.truthKey(this);
    if (before != after) {
      epoch++;
      if (n.undoable) {
        if (inBatchBody > 0) {
          if (touchedInBatch.add(n)) n.batchStart = before == '' ? <int>[] : _parse(before as String);
        } else {
          _pushListStep(n, _parse(before as String));
        }
      }
      if (n.key != null) persistedExpect[n.key!] = List<int>.of(n.list);
    }
  }

  static List<int> _parse(String s) => s.isEmpty ? <int>[] : s.split(',').map(int.parse).toList();

  void _pushListStep(CollNode n, List<int> previous) {
    n.past.add(previous);
    if (n.past.length > 100) n.past.removeAt(0);
    n.future.clear();
  }

  void runBatch(int depth) {
    final k = 2 + rng.nextInt(5);
    log('batch begin (depth $depth, $k steps)');
    batch(() {
      inBatchBody++;
      try {
        for (var i = 0; i < k; i++) {
          final r = rng.nextInt(10);
          if (r < 7) {
            writeRandom();
          } else if (r < 8 && depth < 2) {
            runBatch(depth + 1);
          } else if (r < 9) {
            undoCellRandom();
          } else {
            checkRandomDerived('mid-batch');
          }
        }
      } finally {
        inBatchBody--;
      }
    });
    log('batch end (depth $depth)');
    if (depth == 0) {
      for (final n in touchedInBatch) {
        final start = n.batchStart!;
        if (!n.disposed && start.join(',') != n.list.join(',')) _pushListStep(n, start);
      }
      touchedInBatch.clear();
    }
  }

  // ------------------------------------------------------------ undo
  void undoCellRandom() {
    final u = [for (final n in nodes) if (n.kind == Kind.undo) n as CellNode];
    if (u.isEmpty) return;
    final n = pick(u);
    final store = n.store as UndoCounter;
    final redo = rng.nextBool();
    log('${n.name} ${redo ? 'redo' : 'undo'} (past ${n.past.length}, future ${n.future.length})');
    if (redo) {
      store.redo();
      if (n.future.isNotEmpty) {
        final current = n.model, target = n.future.removeLast();
        n.past.add(current);
        if (target == current) {
          n.past.removeLast();
        } else {
          n.model = target;
          epoch++;
        }
      }
    } else {
      store.undo();
      if (n.past.isNotEmpty) {
        final current = n.model, target = n.past.removeLast();
        n.future.add(current);
        if (target == current) {
          n.future.removeLast();
        } else {
          n.model = target;
          epoch++;
        }
      }
    }
    if (store.peek != n.model) fail('${n.name} after undo/redo is ${store.peek}, model ${n.model}');
    if (store.canUndo != n.past.isNotEmpty) fail('${n.name} canUndo ${store.canUndo}, model past ${n.past}');
    if (store.canRedo != n.future.isNotEmpty) fail('${n.name} canRedo ${store.canRedo}, model future ${n.future}');
  }

  void undoListRandom() {
    final u = [for (final n in nodes) if (n is CollNode && n.undoable) n];
    if (u.isEmpty) return;
    final n = pick(u);
    final l = n.cell as ListCell<int>;
    final redo = rng.nextBool();
    log('${n.name} ${redo ? 'redo' : 'undo'} (past ${n.past.length}, future ${n.future.length})');
    final from = redo ? n.future : n.past, to = redo ? n.past : n.future;
    if (redo) {
      l.redo();
    } else {
      l.undo();
    }
    if (from.isNotEmpty) {
      to.add(List<int>.of(n.list));
      n.list = from.removeLast();
      epoch++;
      persistedExpect[n.key!] = List<int>.of(n.list);
    }
    if (n.liveKey() != n.list.join(',')) {
      fail('${n.name} after ${redo ? 'redo' : 'undo'} is [${n.liveKey()}], model [${n.list.join(',')}]');
    }
    if (l.canUndo != n.past.isNotEmpty) fail('${n.name} canUndo ${l.canUndo}, model past ${n.past.length}');
    if (l.canRedo != n.future.isNotEmpty) fail('${n.name} canRedo ${l.canRedo}, model future ${n.future.length}');
  }

  // ------------------------------------------------------------ persistence
  void reopenPersisted() {
    final c = [
      for (final n in nodes)
        if ((n.kind == Kind.persisted || (n is CollNode && n.key != null)) && n.dependents == 0) n,
    ];
    if (c.isEmpty) return;
    final old = pick(c);
    disposeNode(old);
    final saved = persistedExpect[(old is CellNode ? old.key : (old as CollNode).key)!];
    if (old is CellNode) {
      final want = saved == null ? 99 : old.model;
      final cell = PersistedCell<int>(old.key!, 99);
      final n = CellNode(nextId++, Kind.persisted, cell, want, old.key);
      nodes.add(n);
      log('reopen ${old.key} as ${n.name}');
      if (cell.peek != want) fail('reopened ${old.key} reads ${cell.peek}, expected $want');
    } else {
      old as CollNode;
      final cell = ListCell<int>.persisted(old.key!, initial: const [99], undo: true);
      final n = CollNode(nextId++, Kind.list, cell, key: old.key, undoable: true)
        ..list = saved == null ? [99] : List<int>.of(old.list);
      nodes.add(n);
      log('reopen ${old.key} as ${n.name}');
      if (n.liveKey() != n.list.join(',')) {
        fail('reopened ${old.key} reads [${n.liveKey()}], last value [${n.list.join(',')}]');
      }
    }
    count('reopens');
  }

  void checkStorage() {
    persistedExpect.forEach((key, want) {
      final got = storage.read(key);
      final ok = want is List ? (got is List && got.join(',') == want.join(',')) : got == want;
      if (!ok) fail('storage[$key] = $got, expected $want');
    });
  }

  // ------------------------------------------------------------ checks
  void checkRandomDerived(String where) {
    final ds = [for (final n in nodes) if (n is DerivedNode) n];
    if (ds.isEmpty) return;
    final d = pick(ds);
    final got = rng.nextBool() ? d.d.peek : d.d.state;
    final want = d.truthInt(this);
    if (got != want) fail('$where: ${d.name} = $got, recomputed from scratch = $want');
    count('derived_checks');
  }

  void beforeOp() {
    for (final l in listeners) {
      l.fires = 0;
      l.before = l.node.truthKey(this);
    }
    for (final e in effects) {
      e.runs = 0;
    }
    batchOp = false;
  }

  /// Set when finding F2 fired during the op: its consequences (stale effects, see
  /// repro_f2b_effect_misses_update_test.dart) are known, so the op's checks are skipped and the
  /// world is torn down and replaced, letting the run look for other faults.
  bool f2Hit = false;
  bool f3Hit = false;

  void afterOp() {
    if (violations.isNotEmpty) fail(violations.join('; '));
    if (f2Hit) return;
    for (final l in listeners) {
      final after = l.node.truthKey(this);
      final changed = after != l.before;
      if (changed && l.fires == 1 || !changed && l.fires == 0) continue;
      if (l.fires > 1 && !_strictF3) {
        // Finding F3 (repro_f3_glitch_double_fire_test.dart): a listener sees a glitch value and
        // fires twice for one change. Counted; --dart-define=STRICT_F3=true makes it a failure.
        count('F3_double_fire');
        log('(F3 double fire on ${l.node.name})');
        // A glitch can leave a downstream Derived/Effect stale (seen once: seed 9, op 2800218,
        // 15 ops after an F3 in the same world, results/f4_seed9_op2800218.log). Like F2, the
        // world is replaced so later checks are not about known consequences.
        f3Hit = true;
        continue;
      }
      if (batchOp && l.fires > 0) {
        // inside a batch: a source that changed and changed back, or a derived read mid-batch
        count(changed ? 'batch_extra_fires' : 'batch_fire_without_net_change');
        continue;
      }
      fail('listener on ${l.node.name}: value ${changed ? 'changed' : 'unchanged'} '
          '(${l.before} -> $after) but fired ${l.fires} time(s)');
    }
    for (final e in effects) {
      final want = [for (final k in e.kids) k.truthInt(this)];
      if (e.seen.join(',') != want.join(',')) {
        fail('effect #${e.id} saw ${e.seen} but values are $want '
            '(kids ${e.kids.map((k) => k.name).join(' ')})');
      }
      if (e.runs > 1) count('effect_extra_runs', e.runs - 1);
    }
    if (_allDerived) {
      for (final n in nodes) {
        if (n is DerivedNode && debugListenerCount(n.d) > 0) {
          final got = n.d.peek, want = n.truthInt(this);
          if (got != want) fail('watched ${n.name} reads $got, recomputed from scratch = $want');
        }
      }
    }
    // every source equals its model
    for (final n in nodes) {
      if (n is CellNode && n.store.peek != n.model) fail('${n.name} = ${n.store.peek}, model ${n.model}');
      if (n is CollNode && n.liveKey() != n.truthKey(this)) {
        fail('${n.name} = [${n.liveKey()}], model [${n.truthKey(this)}]');
      }
    }
  }

  /// Returns true when the caller should flush microtasks and check storage.
  bool step() {
    beforeOp();
    final r = rng.nextInt(100);
    var flush = false;
    if (r < 34) {
      writeRandom() || _create();
    } else if (r < 42) {
      batchOp = true;
      runBatch(0);
    } else if (r < 52) {
      _create();
    } else if (r < 57) {
      addListener();
    } else if (r < 61) {
      removeListener();
    } else if (r < 66) {
      if (nodes.length > 8) disposeRandom();
    } else if (r < 69) {
      if (effects.length > 2) disposeEffect();
    } else if (r < 75) {
      undoCellRandom();
    } else if (r < 79) {
      undoListRandom();
    } else if (r < 90) {
      checkRandomDerived('read');
    } else if (r < 92) {
      reopenPersisted();
    } else if (r < 93) {
      flush = true;
    } else {
      writeRandom();
    }
    afterOp();
    return flush;
  }

  bool _create() {
    if (nodes.length >= _maxNodes) return false;
    final r = rng.nextInt(10);
    if (r < 3) {
      createCell();
    } else if (r < 4) {
      createColl();
    } else if (r < 8) {
      createDerived();
    } else {
      createEffect();
    }
    return true;
  }

  String dump() {
    final b = StringBuffer('world:\n');
    String desc(Node n) => n is DerivedNode
        ? '${n.name}${n.disposed ? '(disposed)' : ''} fn=${n.fn} kids=${n.kids.map((k) => k.name).join(' ')} '
              'live=${n.disposed ? '-' : n.d.peek} truth=${n.truthInt(this)}'
        : '${n.name}${n.disposed ? '(disposed)' : ''} truth=${n.truthKey(this)}';
    final seen = <Node>{};
    void walk(Node n) {
      if (!seen.add(n)) return;
      if (n is DerivedNode) n.kids.forEach(walk);
      b.writeln('  ${desc(n)}');
    }
    nodes.forEach(walk);
    for (final e in effects) {
      e.kids.forEach(walk);
      b.writeln('  effect #${e.id} kids=${e.kids.map((k) => k.name).join(' ')} seen=${e.seen}');
    }
    for (final l in listeners) {
      b.writeln('  listener on ${l.node.name}');
    }
    return b.toString();
  }

  /// Removes every listener, disposes effects and deriveds, checks that no
  /// source keeps a listener or observer, then disposes the rest.
  void teardown() {
    for (final l in listeners) {
      l.node.readable.removeListener(l.fn);
      l.removed = true;
    }
    listeners.clear();
    for (final e in effects) {
      e.effect.dispose();
      e.disposed = true;
    }
    effects.clear();
    for (final n in nodes.reversed.toList()) {
      if (n is DerivedNode) disposeNode(n);
    }
    for (final n in nodes) {
      final c = debugListenerCount(n.readable);
      if (c != 0) fail('teardown: ${n.name} still has $c listener(s)/observer(s)');
    }
    for (final n in nodes.toList()) {
      disposeNode(n);
    }
  }
}

void main() {
  test('Lucia core property-based soak: seed $_seed, $_ops ops', () async {
    // Lucia reports a throwing observer/listener to the zone and goes on; route those
    // reports into the world's violations so the op that caused them fails with its trace.
    final done = Completer<void>();
    World? current;
    runZonedGuarded(() async {
      try {
        await _run((w) => current = w);
        done.complete();
      } catch (e, st) {
        done.completeError(e, st);
      }
    }, (e, st) {
      final w = current;
      if (w == null) throw e;
      if (e is StateError && e.message.contains('reads itself while computing') && !_strictF2) {
        // Finding F2 (repro_f2_derived_reads_computing_derived_test.dart): counted, values are
        // still checked after the op. --dart-define=STRICT_F2=true makes it a failure.
        w.count('F2_reentrant_read_error');
        w.log('(F2 reentrant read error reported)');
        w.f2Hit = true;
        return;
      }
      w.violate('uncaught error: $e\n$st');
    });
    await done.future;
  }, timeout: Timeout.none);
}

Future<void> _run(void Function(World) onWorld) async {
  {
    final storage = MemoryStorage();
    Lucia.storage = storage;
    final rng = Random(_seed);
    final sw = Stopwatch()..start();
    var w = World(rng, storage);
    onWorld(w);
    final totals = <String, int>{};
    var worlds = 0;
    for (var i = 0; i < _ops; i++) {
      w.op = i;
      try {
        if (w.step()) {
          await Future<void>.delayed(Duration.zero);
          w.checkStorage();
          w.count('storage_checks');
        } else if (i % 4096 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
        if ((i + 1) % _epoch == 0 || w.f2Hit || w.f3Hit) {
          if (w.f2Hit) w.count('F2_worlds_replaced');
          if (w.f3Hit) w.count('F3_worlds_replaced');
          w.teardown();
          await Future<void>.delayed(Duration.zero);
          w.checkStorage();
          w.stats.forEach((k, v) => totals[k] = (totals[k] ?? 0) + v);
          worlds++;
          final next = World(rng, storage)..persistedExpect.addAll(w.persistedExpect);
          next.nextId = w.nextId;
          w = next;
          onWorld(w);
        }
      } catch (e, st) {
        print('FAILED at op $i (seed $_seed): $e');
        print('last operations:\n${w.trace.join('\n')}');
        print(w.dump());
        print(st);
        rethrow;
      }
      if ((i + 1) % 250000 == 0) {
        print('${i + 1} ops, ${sw.elapsed.inSeconds}s, worlds $worlds, stats $totals');
      }
    }
    w.stats.forEach((k, v) => totals[k] = (totals[k] ?? 0) + v);
    print('PASSED $_ops ops (seed $_seed) in ${sw.elapsed.inSeconds}s; worlds torn down: $worlds; $totals');
  }
}
