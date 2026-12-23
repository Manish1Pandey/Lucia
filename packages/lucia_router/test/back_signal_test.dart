// The "can the app handle back" signal Android gets
// (`SystemNavigator.setFrameworkHandlesBack`): right after every push and
// pop, and once per batch of navigator changes, not once per change.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

import 'router_test.dart' show app, page;

void main() {
  testWidgets('one back signal per navigation, with the right value', (
    tester,
  ) async {
    final sent = <bool>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          sent.add(call.arguments as bool);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final home = Screen('/', () => page('home'));
    final a = Screen('/a', () => page('a'));
    final b = Screen('/b', () => page('b'));
    final nav = Nav(screens: [home, a, b]);
    await app(tester, nav);
    await tester.pumpAndSettle();

    Future<List<bool>> during(void Function() action) async {
      sent.clear();
      action();
      await tester.pumpAndSettle();
      return List.of(sent);
    }

    // Pages change the navigator's history several times per push or pop;
    // each change used to send its own signal.
    var s = await during(() => nav.push<void>(a));
    expect(s, isNotEmpty);
    expect(s.length, lessThanOrEqualTo(2));
    expect(s.last, isTrue);

    s = await during(() => nav.push<void>(b));
    expect(s.length, lessThanOrEqualTo(2));
    expect(s.last, isTrue);

    s = await during(nav.back);
    expect(s.length, lessThanOrEqualTo(2));
    expect(s.last, isTrue);

    s = await during(nav.back);
    expect(s, isNotEmpty);
    expect(s.length, lessThanOrEqualTo(2));
    expect(s.last, isFalse);

    // A new stack of one screen: nothing to go back to.
    s = await during(() => nav.go(b));
    expect(s.last, isFalse);
    s = await during(() => nav.push<void>(a));
    expect(s.last, isTrue);
  });
}
