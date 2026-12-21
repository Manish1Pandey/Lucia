// The comparison app on GetX routing (get 4.7.3).
// get 4.7.3 builds on package:flutter/material.dart (deprecated since
// Flutter 3.47), so this file uses it too: its Theme and Scaffold must be the
// ones GetMaterialApp provides.
// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:get/get.dart';

final signedIn = false.obs;
Worker? signOutWorker;

/// Typed helper: GetX routes are strings.
String detailPath(int id, {String? ref}) => Uri(
  path: '/list/$id',
  queryParameters: ref == null ? null : {'ref': ref},
).toString();

class AuthGuard extends GetMiddleware {
  @override
  RouteSettings? redirect(String? route) =>
      !signedIn.value && !route!.startsWith('/login')
      ? RouteSettings(
          name: Uri(
            path: '/login',
            queryParameters: {'from': route},
          ).toString(),
        )
      : null;
}

/// A fresh router.
Widget createApp() {
  // Middleware only runs on navigation; a worker sends a sign-out to login.
  signOutWorker?.dispose();
  signOutWorker = ever(
    signedIn,
    (bool v) => v ? null : Get.offAllNamed('/login'),
  );
  return GetMaterialApp(
    initialRoute: '/',
    // Never reached while '/' is registered: GetX matches /nope to '/'.
    unknownRoute: GetPage(name: '/404', page: () => const NotFoundPage(null)),
    getPages: [
      GetPage(name: '/login', page: () => const LoginPage()),
      // Every tab location opens the tab frame, which builds the tab stacks.
      for (final name in [
        '/',
        '/list',
        '/list/:id',
        '/settings',
        '/settings/about',
      ])
        GetPage(
          name: name,
          page: () => const TabsFrame(),
          middlewares: [AuthGuard()],
        ),
    ],
  );
}

/// Tab A uses nested navigator 1, tab B nested navigator 2.
int tabOf(String path) => path.startsWith('/settings') ? 1 : 0;

/// The pages under [location], parents first (for deep links into a tab).
List<Route<dynamic>> stackFor(String location) {
  final uri = Uri.parse(location);
  final segments = uri.pathSegments;
  return [
    if (tabOf(uri.path) == 0 && segments.isNotEmpty) routeFor('/'),
    for (var i = 1; i < segments.length; i++)
      routeFor('/${segments.take(i).join('/')}'),
    routeFor(location),
  ];
}

Route<dynamic> routeFor(String location) {
  final uri = Uri.parse(location);
  final id = RegExp(r'^/list/(\d+)$').firstMatch(uri.path)?.group(1);
  final Widget page = switch (uri.path) {
    '/' => const HomePage(),
    '/list' => const ListPage(),
    '/settings' => const SettingsPage(),
    '/settings/about' => const AboutPage(),
    _ when id != null => DetailPage(
      int.parse(id),
      ref: uri.queryParameters['ref'],
    ),
    _ => NotFoundPage(uri.path),
  };
  return GetPageRoute(
    settings: RouteSettings(name: location),
    page: () => page,
  );
}

class TabsFrame extends StatefulWidget {
  const TabsFrame({super.key});

  @override
  State<TabsFrame> createState() => _TabsFrameState();
}

class _TabsFrameState extends State<TabsFrame> {
  int? index;
  // Get.nestedKey(id) is one global key per id; a platform deep link pushes
  // a second frame over this one, so each frame registers keys of its own.
  final navigators = [
    for (var id = 1; id <= 2; id++) Get.keys[id] = GlobalKey<NavigatorState>(),
  ];
  late List<String> initial;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (index != null) return;
    final location = ModalRoute.of(context)!.settings.name!;
    index = tabOf(Uri.parse(location).path);
    initial = [
      index == 0 ? location : '/',
      index == 1 ? location : '/settings',
    ];
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) navigators[index!].currentState!.maybePop();
    },
    child: Scaffold(
      body: IndexedStack(
        index: index,
        children: [
          for (var i = 0; i < 2; i++)
            Navigator(
              key: navigators[i],
              initialRoute: initial[i],
              onGenerateInitialRoutes: (_, location) => stackFor(location),
              onGenerateRoute: (settings) => routeFor(settings.name!),
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index!,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.store), label: 'Tab A'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Tab B'),
        ],
      ),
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
        final name = ModalRoute.of(context)!.settings.name!;
        Get.offAllNamed(Uri.parse(name).queryParameters['from'] ?? '/');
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
      onPressed: () => Get.toNamed('/list', id: 1),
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
    final picked = await Get.toNamed<String>(
      detailPath(id, ref: 'list'),
      id: 1,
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
          onPressed: () => Get.back(result: 'picked $id', id: 1),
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
          onPressed: () => Get.toNamed('/settings/about', id: 2),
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
  /// GetX gives the unknownRoute page no access to the unknown URL, so
  /// [path] is null there; nested tab URLs pass it.
  const NotFoundPage(this.path, {super.key});
  final String? path;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: Text(path == null ? 'Not found' : 'Not found: $path')),
  );
}
