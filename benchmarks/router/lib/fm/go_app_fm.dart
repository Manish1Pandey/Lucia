// Copy of go_app.dart on package:flutter/material.dart (see lucia_app_fm.dart).
// The comparison app on go_router.
import 'package:go_router/go_router.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final signedIn = ValueNotifier(false);
late GoRouter router;

/// Typed helper: go_router paths are strings without go_router_builder.
String detailPath(int id, {String? ref}) => Uri(
  path: '/list/$id',
  queryParameters: ref == null ? null : {'ref': ref},
).toString();

/// A fresh router.
Widget createApp() {
  router = GoRouter(
    restorationScopeId: 'router',
    refreshListenable: signedIn,
    redirect: (context, state) =>
        !signedIn.value && state.matchedLocation != '/login'
        ? Uri(
            path: '/login',
            queryParameters: {'from': state.uri.toString()},
          ).toString()
        : null,
    errorBuilder: (context, state) => NotFoundPage(state.uri.path),
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      StatefulShellRoute.indexedStack(
        restorationScopeId: 'shell',
        pageBuilder: (context, state, shell) => MaterialPage(
          restorationId: 'shell',
          child: TabsFrame(shell: shell),
        ),
        branches: [
          StatefulShellBranch(
            restorationScopeId: 'a',
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => const HomePage(),
                routes: [
                  GoRoute(
                    path: 'list',
                    builder: (_, _) => const ListPage(),
                    routes: [
                      GoRoute(
                        path: r':id(\d+)',
                        builder: (_, state) => DetailPage(
                          int.parse(state.pathParameters['id']!),
                          ref: state.uri.queryParameters['ref'],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            restorationScopeId: 'b',
            routes: [
              GoRoute(
                path: '/settings',
                builder: (_, _) => const SettingsPage(),
                routes: [
                  GoRoute(path: 'about', builder: (_, _) => const AboutPage()),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  return MaterialApp.router(routerConfig: router, restorationScopeId: 'app');
}

class TabsFrame extends StatelessWidget {
  const TabsFrame({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: shell,
    bottomNavigationBar: NavigationBar(
      selectedIndex: shell.currentIndex,
      onDestinationSelected: (i) =>
          shell.goBranch(i, initialLocation: i == shell.currentIndex),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.store), label: 'Tab A'),
        NavigationDestination(icon: Icon(Icons.settings), label: 'Tab B'),
      ],
    ),
  );
}

class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Login')),
    body: FilledButton(
      onPressed: () {
        signedIn.value = true;
        router.go(GoRouterState.of(context).uri.queryParameters['from'] ?? '/');
      },
      child: const Text('Sign in'),
    ),
  );
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Home')),
    body: FilledButton(
      onPressed: () => router.push('/list'),
      child: const Text('Open list'),
    ),
  );
}

class ListPage extends StatefulWidget {
  const ListPage({super.key});

  @override
  State<ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<ListPage> {
  String? result;

  Future<void> open(int id) async {
    final picked = await router.push<String>(detailPath(id, ref: 'list'));
    setState(() => result = picked);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('List')),
    body: ListView(
      children: [
        Text('Result: $result'),
        for (var id = 1; id <= 3; id++)
          ListTile(title: Text('Item $id'), onTap: () => open(id)),
      ],
    ),
  );
}

class DetailPage extends StatelessWidget {
  const DetailPage(this.id, {super.key, this.ref});
  final int id;
  final String? ref;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Detail $id')),
    body: Column(
      children: [
        Text('ref: $ref'),
        Text('next: ${id + 1}'),
        FilledButton(
          onPressed: () => router.pop('picked $id'),
          child: const Text('Pick'),
        ),
      ],
    ),
  );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int taps = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: Column(
      children: [
        TextButton(
          onPressed: () => setState(() => taps++),
          child: Text('Taps: $taps'),
        ),
        TextButton(
          onPressed: () => signedIn.value = false,
          child: const Text('Sign out'),
        ),
        TextButton(
          onPressed: () => router.push('/settings/about'),
          child: const Text('Open about'),
        ),
      ],
    ),
  );
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) =>
      Scaffold(appBar: AppBar(title: const Text('About')));
}

class NotFoundPage extends StatelessWidget {
  const NotFoundPage(this.path, {super.key});
  final String path;

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text('Not found: $path')));
}
