// lucia_router: regressions from the twelfth bug sweep — autoEndDetour
// keeps a detour screen whose path value is a custom Param type without
// `==` instead of opening it again on every store-driven recheck.

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

const white = Color(0xFFFFFFFF);

Widget page(String t) => ColoredBox(
  color: white,
  child: Center(child: Text(t)),
);

Future<void> start(WidgetTester tester, Nav nav) async {
  await tester.pumpWidget(WidgetsApp.router(color: white, routerConfig: nav));
  await tester.pumpAndSettle();
}

/// A path value with identity equality: two `Mode('otp')` are not `==`.
final class Mode {
  Mode(this.name);
  final String name;
}

void main() {
  testWidgets('a detour with a custom Param path value without == stays '
      'put when a guard input changes', (tester) async {
    final signedIn = false.cell;
    final busy = false.cell;
    var entered = 0;
    final login = Screen1<Mode>(
      '/login/:mode',
      (m) => page('login ${m.name}'),
      param: Param<Mode>(parse: Mode.new, format: (m) => m.name),
      onEnter: (_) => entered++,
    );
    final home = Screen('/', () => page('home'));
    final profile = Screen('/profile', () => page('profile'));
    final nav = Nav(
      screens: [login, home, profile],
      guard: (to) {
        busy.value;
        return signedIn.value ||
                identical(to.screen, login) ||
                identical(to.screen, home)
            ? null
            : to.detour(login(Mode('otp')));
      },
    );
    addTearDown(nav.dispose);
    await start(tester, nav);
    // The same detour written with an extra query, so a recheck that
    // counts it as moving on shows up as a new location.
    nav.goUrl('/login/otp?from=%2Fprofile&step=2');
    await tester.pumpAndSettle();
    final shown = nav.location;
    expect(shown, '/login/otp?from=%2Fprofile&step=2');
    expect(find.text('login otp'), findsOneWidget);
    final before = entered;

    busy.value = true;
    await tester.pumpAndSettle();
    busy.value = false;
    await tester.pumpAndSettle();
    expect(nav.location, shown);
    expect(entered, before);

    signedIn.value = true;
    await tester.pumpAndSettle();
    expect(nav.location, '/profile');
    expect(find.text('profile'), findsOneWidget);
  });
}
