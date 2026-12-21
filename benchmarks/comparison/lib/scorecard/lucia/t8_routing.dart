import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_router/lucia_router.dart';
import 'package:material_ui/material_ui.dart';

import '../tap.dart';

final signedIn = false.cell;
final bought = Cell<bool?>(null);

final signIn = Screen(
  '/sign-in',
  () => tap('Sign in', () => signedIn.value = true),
);
final product = Screen1<int>(
  '/products/:id',
  (id) =>
      Column(children: [Text('Product $id'), tap('Buy', () => nav.back(true))]),
);
final home = Screen(
  '/',
  () => Column(
    children: [
      Watch((_) => Text('Bought: ${bought.value}')),
      tap(
        'Open 7',
        () async => bought.value = await nav.push<bool>(product(7)),
      ),
    ],
  ),
);
final account = Screen(
  '/account',
  () => tap('Sign out', () => signedIn.value = false),
);

final Nav nav = Nav(
  screens: [
    signIn,
    product,
    Tabs(
      tabs: [home, account],
      builder: (context, tabs) => Column(
        children: [
          Expanded(child: tabs.view),
          Row(
            children: [
              tap('Home', () => tabs.select(0)),
              tap('Account', () => tabs.select(1)),
            ],
          ),
        ],
      ),
    ),
  ],
  guard: (to) {
    final atSignIn = identical(to.screen, signIn);
    if (signedIn.value) return atSignIn ? home : null;
    return atSignIn ? null : signIn;
  },
);

Widget t8App() => MaterialApp.router(routerConfig: nav);
