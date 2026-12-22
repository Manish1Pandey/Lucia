// Web harness: one library per page load, timed with performance.now().
// Same phases as lucia-comparison/test/scale_bench_test.dart "scale ops".
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'holders_pure.dart';

extension type _Port._(JSObject _) implements JSObject {
  external set onmessage(JSFunction f);
  external void postMessage(JSAny? m);
}

@JS('MessageChannel')
extension type _Channel._(JSObject _) implements JSObject {
  external factory _Channel();
  external _Port get port1;
  external _Port get port2;
}

void _useMessageChannelYield() {
  final ch = _Channel();
  Completer<void>? waiting;
  ch.port1.onmessage = ((JSAny? _) {
    final c = waiting;
    waiting = null;
    c?.complete();
  }).toJS;
  yieldTurn = () {
    final c = waiting = Completer<void>();
    ch.port2.postMessage(null);
    return c.future;
  };
}

@JS('performance.now')
external double _now();

const opsHolders = 10000;
final repeats = int.parse(Uri.base.queryParameters['reps'] ?? '10000');
final passes = int.parse(Uri.base.queryParameters['passes'] ?? '1');
/// `?gc=1` (Chrome started with --js-flags=--expose-gc): a full GC right
/// before the timed 10x dispose, the same for every library, so a
/// collection of earlier garbage does not land inside the timed window.
final gcBefore = Uri.base.queryParameters['gc'] == '1';
void _fullGc() {
  if (gcBefore && globalContext.has('gc')) globalContext.callMethod('gc'.toJS);
}

final disposeRounds = int.parse(Uri.base.queryParameters['drounds'] ?? '10');
int _value = 0;

double _median(List<double> xs) => (xs.toList()..sort())[xs.length ~/ 2];

/// Runs the bench for [name]; returns the JSON line.
Future<String> runBench(
  String name,
  Map<String, Holders Function()> row, {
  int measured = 7,
}) async {
  _useMessageChannelYield();
  final make = row[name]!;
  Future<Map<String, double>> run() async {
    final h = make();
    var t = _now();
    h.create(opsHolders);
    final create = _now() - t;
    await h.flush();
    calls = 0;
    const mid = opsHolders ~/ 2;
    t = _now();
    for (var r = 0; r < repeats; r++) {
      h.set(mid, ++_value);
    }
    await h.flush();
    final one = _now() - t;
    t = _now();
    for (var p = 0; p < passes; p++) {
      for (var i = 0; i < opsHolders; i++) {
        h.set(i, ++_value);
      }
    }
    await h.flush();
    final all = _now() - t;
    final okMany = calls == repeats + opsHolders * passes;
    t = _now();
    await h.dispose();
    await h.flush();
    final disposed = _now() - t;
    // Empty flush cost, so the timer-hop share is visible.
    t = _now();
    await h.flush();
    final flushOnly = _now() - t;
    if (!okMany) throw StateError('listener calls wrong: $calls');
    // Dispose at 10x scale: one 10,000-store dispose is only 6-10 ticks
    // of the browser's 5 us timer. Build [disposeRounds] more populations
    // (untimed), then time disposing all of them, the same for every
    // library.
    final more = [for (var r = 0; r < disposeRounds; r++) make()];
    for (final m in more) {
      m.create(opsHolders);
    }
    await h.flush();
    _fullGc();
    t = _now();
    for (final m in more) {
      await m.dispose();
    }
    await h.flush();
    final disposedBig = _now() - t;
    return {
      'create_ms': create,
      'change_one_ms': one,
      'change_all_ms': all,
      'dispose_ms': disposed,
      'dispose${disposeRounds}x_ms': disposedBig,
      'flush_ms': flushOnly,
    };
  }

  // Warm-up like the VM bench: 20 runs or 0.5 s, whichever first.
  final w0 = _now();
  for (var i = 0; i < 20 && _now() - w0 < 500; i++) {
    await run();
  }
  final runs = [for (var i = 0; i < measured; i++) await run()];
  final keys = runs.first.keys;
  return jsonEncode({
    'lib': name,
    'holders': opsHolders,
    'runs': measured,
    'reps': repeats,
    'passes': passes,
    for (final k in keys) '${k}_min': runs.map((r) => r[k]!).reduce((a, b) => a < b ? a : b),
    for (final k in keys) '${k}_med': _median([for (final r in runs) r[k]!]),
  });
}

/// Paired mode (`?pair=Lucia,Provider&pp=40`): one page, every pass runs
/// each named library once, back to back, start rotated by one per pass:
/// build [disposeRounds] populations of [opsHolders] stores (untimed), then
/// time disposing all of them, the same steps as `dispose<N>x_ms` above.
/// One pass is one pair, so a GC or a slow moment of the browser that lasts
/// longer than a pass hits every library alike. Returns the JSON line with
/// the per-pass ms of each library, in pass order.
Future<String> runPaired(
  List<String> names,
  Map<String, Holders Function()> row, {
  int pairs = 40,
  int warmUp = 5,
}) async {
  _useMessageChannelYield();
  final out = {for (final n in names) n: <double>[]};
  for (var k = 0; k < warmUp + pairs; k++) {
    for (var j = 0; j < names.length; j++) {
      final name = names[(j + k) % names.length];
      final make = row[name]!;
      final more = [for (var r = 0; r < disposeRounds; r++) make()];
      for (final m in more) {
        m.create(opsHolders);
      }
      await more.first.flush();
      _fullGc();
      final t = _now();
      for (final m in more) {
        await m.dispose();
      }
      await more.first.flush();
      final ms = _now() - t;
      if (k >= warmUp) out[name]!.add(ms);
    }
  }
  return jsonEncode({'paired': out, 'drounds': disposeRounds});
}
