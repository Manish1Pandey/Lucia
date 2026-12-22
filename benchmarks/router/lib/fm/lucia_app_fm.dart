// Copy of lucia_app.dart on package:flutter/material.dart, the UI library the
// GetX app must use, so row 58 compares the routers on one UI library.
// (lucia_router app)
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_router/lucia_router.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Signed in or not.
class Auth extends Store<bool> {
  Auth() : super(false);
  void signIn() => set(true);
  void signOut() => set(false);
}

final auth = Auth();
late Nav nav;

final login = Screen('/login', () => const LoginPage());
final home = Screen('/', () => const HomePage(), children: [list]);
final list = Screen('list', () => const ListPage(), children: [detail]);
final detail = Screen1<int>(':id', DetailPage.new);
final settings = Screen(
  '/settings',
  () => const SettingsPage(),
  children: [about],
);
final about = Screen('about', () => const AboutPage());

/// A fresh router. [heroes] is passed to the [Tabs] (`heroes: false`: no
/// hero controller on the tabs' navigators, as GetX's nested navigators).
Widget createApp({bool heroes = true}) {
  nav = Nav(
    screens: [
      login,
      Tabs(tabs: [home, settings], builder: tabsFrame, heroes: heroes),
    ],
    // Signed out: to login, and back to the original URL after signing in.
    guard: (to) =>
        auth.state || identical(to.screen, login) ? null : to.detour(login),
    notFound: (uri) => NotFoundPage(uri.path),
  );
  return MaterialApp.router(routerConfig: nav, restorationScopeId: 'app');
}

Widget tabsFrame(BuildContext context, TabsView tabs) => Scaffold(
  body: tabs.view,
  bottomNavigationBar: NavigationBar(
    selectedIndex: tabs.index,
    onDestinationSelected: tabs.select,
    destinations: const [
      NavigationDestination(icon: Icon(Icons.store), label: 'Tab A'),
      NavigationDestination(icon: Icon(Icons.settings), label: 'Tab B'),
    ],
  ),
);

class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Login')),
    body: FilledButton(
      onPressed: auth.signIn, // the guard's detour returns by itself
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
      onPressed: () => nav.push(list),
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
    final picked = await nav.push<String>(
      detail(id).withQuery({'ref': 'list'}),
    );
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
  const DetailPage(this.id, {super.key});
  final int id;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Detail $id')),
    body: Column(
      children: [
        Text('ref: ${context.query['ref']}'),
        Text('next: ${id + 1}'),
        FilledButton(
          onPressed: () => nav.back('picked $id'),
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
        TextButton(onPressed: auth.signOut, child: const Text('Sign out')),
        TextButton(
          onPressed: () => nav.push(about),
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
