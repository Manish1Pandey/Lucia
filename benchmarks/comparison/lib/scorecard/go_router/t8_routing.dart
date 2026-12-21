import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../tap.dart';

final signedIn = ValueNotifier(false);
final bought = ValueNotifier<bool?>(null);

final router = GoRouter(
  refreshListenable: signedIn,
  redirect: (context, state) {
    final atSignIn = state.matchedLocation == '/sign-in';
    if (signedIn.value) return atSignIn ? '/' : null;
    return atSignIn ? null : '/sign-in';
  },
  routes: [
    GoRoute(
      path: '/sign-in',
      builder: (context, state) => tap('Sign in', () => signedIn.value = true),
    ),
    GoRoute(
      path: '/products/:id',
      builder: (context, state) {
        final id = int.parse(state.pathParameters['id']!);
        return Column(
          children: [Text('Product $id'), tap('Buy', () => context.pop(true))],
        );
      },
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => Column(
        children: [
          Expanded(child: shell),
          Row(
            children: [
              tap('Home', () => shell.goBranch(0)),
              tap('Account', () => shell.goBranch(1)),
            ],
          ),
        ],
      ),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Column(
                children: [
                  ValueListenableBuilder(
                    valueListenable: bought,
                    builder: (context, value, _) => Text('Bought: $value'),
                  ),
                  tap(
                    'Open 7',
                    () async =>
                        bought.value = await context.push<bool>('/products/7'),
                  ),
                ],
              ),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/account',
              builder: (context, state) =>
                  tap('Sign out', () => signedIn.value = false),
            ),
          ],
        ),
      ],
    ),
  ],
);

Widget t8App() => MaterialApp.router(routerConfig: router);
