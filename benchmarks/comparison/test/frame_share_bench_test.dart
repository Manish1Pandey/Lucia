// How much of a cart add is the state library's own work (not Flutter's):
// the tracked `fold` that Lucia's "Total" Watch runs over the cart, against
// the same fold over a plain list. Run alone:
//   flutter test test/frame_share_bench_test.dart
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/shared.dart';

void main() {
  test('tracked fold vs plain fold (170 items)', () {
    final cart = ListCell<Product>();
    for (var i = 0; i < 170; i++) {
      cart.add(catalog[i % catalog.length]);
    }
    final plain = List<Product>.of(cart.peek);
    final tracked = Derived(() => cart.fold(0, (s, p) => s + p.price));
    var sink = 0;
    double run(void Function() body) {
      for (var i = 0; i < 20000; i++) {
        body();
      }
      final times = <int>[];
      for (var r = 0; r < 7; r++) {
        final sw = Stopwatch()..start();
        for (var i = 0; i < 20000; i++) {
          body();
        }
        times.add(sw.elapsedMicroseconds);
      }
      times.sort();
      return times[3] * 1000 / 20000;
    }

    final p = catalog.first;
    final trackedNs = run(() {
      cart[0] = cart.peek[0] == p ? catalog[1] : p; // invalidate
      sink += tracked.state;
    });
    final untrackedNs = run(() {
      cart[0] = cart.peek[0] == p ? catalog[1] : p;
      sink += cart.peek.fold(0, (s, p) => s + p.price);
    });
    final plainNs = run(() {
      plain[0] = plain[0] == p ? catalog[1] : p;
      sink += plain.fold(0, (s, p) => s + p.price);
    });
    // ignore: avoid_print
    print(
      'SHARE tracked_fold_ns=${trackedNs.toStringAsFixed(0)} '
      'untracked_fold_ns=${untrackedNs.toStringAsFixed(0)} '
      'plain_fold_ns=${plainNs.toStringAsFixed(0)} sink=${sink & 1}',
    );
  });
}
