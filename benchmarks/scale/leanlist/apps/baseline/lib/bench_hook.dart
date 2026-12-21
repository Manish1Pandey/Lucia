// Startup/memory bench driver shared by every app in lucia-e2e/startup/apps.
// After the first frame is rasterized it prints the wall clock (host compares it with
// its own launch time on the same machine), waits for the app to settle, then makes
// exactly 10,000 state changes through the library's own callbacks (50 per frame),
// and prints markers the host scripts wait for.
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'bench_report.dart' if (dart.library.js_interop) 'bench_report_web.dart';

class Bench {
  static VoidCallback? inc;
  static void Function(String)? add;
  static void Function(int)? toggle;
  static bool _started = false;
  static int? _mainUs;

  /// Called first thing in main(): splits start-up into launch -> main (engine, VM, kernel load)
  /// and main -> first frame (the app and its library).
  static void markMain() => _mainUs ??= DateTime.now().microsecondsSinceEpoch;

  static void start() {
    if (_started) return;
    _started = true;
    final binding = WidgetsFlutterBinding.ensureInitialized();
    // On the web waitUntilFirstFrameRasterized never completed in headless Chrome (no frame
    // timings), so there the chain starts after the first frame's post-frame callback; the web
    // start-up time itself is taken from the engine's flutter-first-frame event in index.html.
    final firstFrame = kIsWeb ? _afterFirstFrame(binding) : binding.waitUntilFirstFrameRasterized;
    firstFrame.then((_) {
      final wall = DateTime.now().microsecondsSinceEpoch;
      _emit('LB_FIRST_FRAME wall_us=${_us(wall)}${_mainUs == null ? '' : ' main_us=${_us(_mainUs!)}'}');
      Future<void>.delayed(const Duration(seconds: 6), () {
        _emit('LB_SETTLED');
        Future<void>.delayed(const Duration(seconds: 6), _stress);
      });
    });
  }

  static Future<void> _afterFirstFrame(WidgetsBinding binding) {
    final done = Completer<void>();
    binding.addPostFrameCallback((_) => done.complete());
    return done.future;
  }

  static Future<void> _stress() async {
    final sw = Stopwatch()..start();
    var n = 0, adds = 0, frames = 0;
    while (n < 10000) {
      for (var i = 0; i < 50 && n < 10000; i++, n++) {
        if (i == 0 && adds < 20) {
          add!('t$adds');
          adds++;
        } else if (i == 25 && adds > 0) {
          toggle!(n % adds);
        } else {
          inc!();
        }
      }
      frames++;
      await SchedulerBinding.instance.endOfFrame;
    }
    await SchedulerBinding.instance.endOfFrame;
    _emit('LB_STRESSED changes=$n frames=$frames ms=${sw.elapsedMilliseconds}');
    Future<void>.delayed(const Duration(seconds: 6), () => _emit('LB_STRESS_SETTLED'));
  }

  // Epoch microseconds are beyond V8's small-int range; printing them in two
  // small halves keeps the text identical without number-to-string of a heap number.
  static String _us(int v) => '${v ~/ 1000000000}${(v % 1000000000).toString().padLeft(9, '0')}';

  static void _emit(String line) {
    // ignore: avoid_print
    print(line);
    report(line);
  }
}
