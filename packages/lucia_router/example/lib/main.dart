// A small shop: typed screens, a sign-in guard that follows the Auth
// store, a checkout flow with its own store, and tabs.
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:lucia_router/lucia_router.dart';
import 'package:material_ui/material_ui.dart';

/// Signed in or not.
class Auth extends Store<bool> {
  /// Starts signed out.
  Auth() : super(false);

  /// Signs in.
  void signIn() => set(true);

  /// Signs out.
  void signOut() => set(false);
}

/// Items in the checkout, alive while the checkout screens are open.
class Basket extends Store<List<int>> {
  /// Starts empty.
  Basket() : super(const []);

  /// Adds product [id].
  void add(int id) => set([...state, id]);
}

final auth = Auth();

final signIn = Screen('/sign-in', () => const SignInPage());
final products = Screen(
  '/products',
  () => const ProductsPage(),
  children: [product],
);
final product = Screen1<int>('items/:id', ProductPage.new);
final account = Screen('/account', () => const AccountPage());
final checkout = Screen(
  '/checkout',
  () => const CheckoutPage(),
  stores: [Basket.new],
  children: [pay],
);
final pay = Screen('pay', () => const PayPage(), kind: ScreenKind.sheet);

final nav = Nav(
  initial: '/products',
  screens: [
    signIn,
    Tabs(tabs: [products, account], builder: tabsFrame),
    checkout,
  ],
  // Sheets get the theme's Material surface (lucia_router itself draws
  // them with widgets only).
  style: const NavStyle(sheetFrame: materialSheet),
  // Runs again by itself when `auth` changes: signing out anywhere shows
  // the sign-in screen, signing in leaves it.
  guard: (to) {
    final atSignIn = identical(to.screen, signIn);
    if (!auth.state) return atSignIn ? null : signIn;
    return atSignIn ? products : null;
  },
);

void main() {
  usePathUrlStrategy();
  runApp(MaterialApp.router(routerConfig: nav, restorationScopeId: 'app'));
}

/// The frame of every sheet: the theme's surface, so Material widgets
/// inside (ink, list tiles) have their Material.
Widget materialSheet(BuildContext context, Widget child) => Material(
  color: Theme.of(context).colorScheme.surfaceContainerLow,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  clipBehavior: Clip.antiAlias,
  child: child,
);

/// The frame around the tabs.
Widget tabsFrame(BuildContext context, TabsView tabs) => Scaffold(
  body: tabs.view,
  bottomNavigationBar: NavigationBar(
    selectedIndex: tabs.index,
    onDestinationSelected: tabs.select,
    destinations: const [
      NavigationDestination(icon: Icon(Icons.store), label: 'Products'),
      NavigationDestination(icon: Icon(Icons.person), label: 'Account'),
    ],
  ),
);

/// Sign in.
class SignInPage extends StatelessWidget {
  /// Creates the page.
  const SignInPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: FilledButton(onPressed: auth.signIn, child: const Text('Sign in')),
    ),
  );
}

/// The product list.
class ProductsPage extends StatelessWidget {
  /// Creates the page.
  const ProductsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Products')),
    body: ListView(
      children: [
        for (var id = 1; id <= 3; id++)
          ListTile(
            title: Text('Product $id'),
            onTap: () => nav.push(product(id)),
          ),
      ],
    ),
  );
}

/// One product.
class ProductPage extends StatelessWidget {
  /// Creates the page for product [id].
  const ProductPage(this.id, {super.key});

  /// The product.
  final int id;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Product $id')),
    body: Center(
      child: FilledButton(
        onPressed: () => nav.go(checkout),
        child: const Text('Check out'),
      ),
    ),
  );
}

/// The account tab.
class AccountPage extends StatelessWidget {
  /// Creates the page.
  const AccountPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Account')),
    body: Center(
      child: OutlinedButton(
        onPressed: auth.signOut,
        child: const Text('Sign out'),
      ),
    ),
  );
}

/// The checkout; owns the [Basket].
class CheckoutPage extends StatelessWidget {
  /// Creates the page.
  const CheckoutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final basket = context.of<Basket>();
    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: Center(child: Watch((_) => Text('${basket.state.length} item(s)'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final paid = await nav.push<bool>(pay);
          if (paid ?? false) nav.snack('Paid');
        },
        label: const Text('Pay'),
      ),
    );
  }
}

/// Payment, as a sheet; reads the checkout's [Basket].
class PayPage extends StatelessWidget {
  /// Creates the page.
  const PayPage({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: FilledButton(
      onPressed: () {
        context.of<Basket>().add(1);
        nav.back(true);
      },
      child: const Text('Pay now'),
    ),
  );
}
