// Presentational widgets shared by both apps: they take values and
// callbacks only, so each app's own code is just state + wiring.
import 'package:material_ui/material_ui.dart';

import 'keys.dart';
import 'metrics.dart';
import 'models.dart';

class LoginView extends StatefulWidget {
  const LoginView({
    super.key,
    required this.busy,
    required this.error,
    required this.onSubmit,
  });

  final bool busy;
  final String? error;
  final void Function(String email, String password) onSubmit;

  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Metrics.build('LoginView');
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              key: K.email,
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            TextField(
              key: K.password,
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            const SizedBox(height: 16),
            if (widget.error != null)
              Text(
                widget.error!,
                key: K.loginError,
                style: const TextStyle(color: Colors.red),
              ),
            FilledButton(
              key: K.signIn,
              onPressed: widget.busy
                  ? null
                  : () => widget.onSubmit(_email.text, _password.text),
              child: Text(widget.busy ? 'Signing in…' : 'Sign in'),
            ),
          ],
        ),
      ),
    );
  }
}

class HomeView extends StatelessWidget {
  const HomeView({
    super.key,
    required this.list,
    required this.cartCount,
    required this.onSearch,
    required this.onCart,
    required this.onOrders,
    required this.onSettings,
  });

  final Widget list;
  final Widget cartCount;
  final void Function(String query) onSearch;
  final VoidCallback onCart;
  final VoidCallback onOrders;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    Metrics.build('HomeView');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Shop'),
        actions: [
          IconButton(
            key: K.ordersButton,
            onPressed: onOrders,
            icon: const Icon(Icons.receipt_long),
          ),
          IconButton(
            key: K.settingsButton,
            onPressed: onSettings,
            icon: const Icon(Icons.settings),
          ),
          TextButton(key: K.cartButton, onPressed: onCart, child: cartCount),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              key: K.search,
              onChanged: onSearch,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search',
              ),
            ),
          ),
          Expanded(child: list),
        ],
      ),
    );
  }
}

class CartBadge extends StatelessWidget {
  const CartBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    Metrics.build('CartBadge');
    return Text('Cart ($count)', key: K.cartBadge);
  }
}

class ProductListView extends StatelessWidget {
  const ProductListView({
    super.key,
    required this.items,
    required this.hasMore,
    required this.loading,
    required this.error,
    required this.offline,
    required this.onLoadMore,
    required this.onRefresh,
    required this.onOpen,
  });

  final List<Product> items;
  final bool hasMore;
  final bool loading;
  final String? error;
  final bool offline;
  final VoidCallback onLoadMore;
  final Future<void> Function() onRefresh;
  final void Function(Product product) onOpen;

  @override
  Widget build(BuildContext context) {
    Metrics.build('ProductListView');
    return Column(
      children: [
        if (offline)
          Container(
            key: K.offlineBanner,
            color: Colors.amber,
            padding: const EdgeInsets.all(8),
            width: double.infinity,
            child: const Text('Offline: showing saved products'),
          ),
        if (error != null && !offline) Text(error!, key: K.listError),
        Expanded(
          child: RefreshIndicator(
            onRefresh: onRefresh,
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (hasMore && !loading && n.metrics.extentAfter < 300) {
                  onLoadMore();
                }
                return false;
              },
              child: ListView.builder(
                key: K.productList,
                itemCount: items.length + (hasMore || loading ? 1 : 0),
                itemExtent: 72,
                itemBuilder: (context, i) => i < items.length
                    ? ProductTile(items[i], onTap: () => onOpen(items[i]))
                    : const Center(child: CircularProgressIndicator()),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class ProductTile extends StatelessWidget {
  const ProductTile(this.product, {super.key, required this.onTap});

  final Product product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Metrics.build('ProductTile');
    return ListTile(
      key: K.product(product.id),
      title: Text(product.name),
      subtitle: Text(money(product.cents)),
      onTap: onTap,
    );
  }
}

class DetailView extends StatelessWidget {
  const DetailView({
    super.key,
    required this.product,
    required this.error,
    required this.liked,
    required this.onLike,
    required this.onAdd,
  });

  final Product? product;
  final String? error;
  final bool liked;
  final VoidCallback onLike;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    Metrics.build('DetailView');
    final p = product;
    return Scaffold(
      appBar: AppBar(title: const Text('Product')),
      body: p == null
          ? Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : Text(error!),
            )
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    key: K.detailName,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(money(p.cents)),
                  const SizedBox(height: 8),
                  Text(p.description),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      IconButton(
                        key: K.like,
                        onPressed: onLike,
                        icon: Icon(
                          liked ? Icons.favorite : Icons.favorite_border,
                        ),
                      ),
                      FilledButton(
                        key: K.addToCart,
                        onPressed: onAdd,
                        child: const Text('Add to cart'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}

class CartView extends StatelessWidget {
  const CartView({
    super.key,
    required this.lines,
    required this.total,
    required this.onInc,
    required this.onDec,
    required this.onCheckout,
  });

  final List<CartLine> lines;
  final int total;
  final void Function(Product product) onInc;
  final void Function(Product product) onDec;
  final VoidCallback onCheckout;

  @override
  Widget build(BuildContext context) {
    Metrics.build('CartView');
    return Scaffold(
      appBar: AppBar(title: const Text('Cart')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              children: [
                for (final line in lines)
                  ListTile(
                    title: Text(line.product.name),
                    subtitle: Text(
                      '${line.qty} × ${money(line.product.cents)}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: K.dec(line.product.id),
                          onPressed: () => onDec(line.product),
                          icon: const Icon(Icons.remove),
                        ),
                        IconButton(
                          key: K.inc(line.product.id),
                          onPressed: () => onInc(line.product),
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Text('Total ${money(total)}', key: K.cartTotal),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              key: K.checkout,
              onPressed: lines.isEmpty ? null : onCheckout,
              child: const Text('Checkout'),
            ),
          ),
        ],
      ),
    );
  }
}

class CheckoutView extends StatefulWidget {
  const CheckoutView({
    super.key,
    required this.total,
    required this.busy,
    required this.error,
    required this.onPay,
  });

  final int total;
  final bool busy;
  final String? error;
  final void Function(String address, String card) onPay;

  @override
  State<CheckoutView> createState() => _CheckoutViewState();
}

class _CheckoutViewState extends State<CheckoutView> {
  final _address = TextEditingController();
  final _card = TextEditingController();

  @override
  void dispose() {
    _address.dispose();
    _card.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Metrics.build('CheckoutView');
    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text('Pay ${money(widget.total)}'),
            TextField(
              key: K.address,
              controller: _address,
              decoration: const InputDecoration(labelText: 'Address'),
            ),
            TextField(
              key: K.card,
              controller: _card,
              decoration: const InputDecoration(labelText: 'Card'),
            ),
            const SizedBox(height: 16),
            if (widget.error != null)
              Text(
                widget.error!,
                key: K.checkoutError,
                style: const TextStyle(color: Colors.red),
              ),
            FilledButton(
              key: K.pay,
              onPressed: widget.busy
                  ? null
                  : () => widget.onPay(_address.text, _card.text),
              child: Text(widget.busy ? 'Paying…' : 'Pay'),
            ),
          ],
        ),
      ),
    );
  }
}

class ConfirmationView extends StatelessWidget {
  const ConfirmationView({
    super.key,
    required this.order,
    required this.onDone,
  });

  final Order order;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    Metrics.build('ConfirmationView');
    return Scaffold(
      appBar: AppBar(title: const Text('Thank you')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Order #${order.id} paid: ${money(order.cents)}',
              key: K.confirmation,
            ),
            FilledButton(
              key: K.done,
              onPressed: onDone,
              child: const Text('Back to shop'),
            ),
          ],
        ),
      ),
    );
  }
}

class OrdersView extends StatelessWidget {
  const OrdersView({super.key, required this.orders});

  final List<Order> orders;

  @override
  Widget build(BuildContext context) {
    Metrics.build('OrdersView');
    return Scaffold(
      appBar: AppBar(title: const Text('Orders')),
      body: orders.isEmpty
          ? const Center(child: Text('No orders yet'))
          : ListView(
              children: [
                for (final o in orders)
                  ListTile(
                    key: K.order(o.id),
                    title: Text('Order #${o.id}'),
                    subtitle: Text('${money(o.cents)} to ${o.address}'),
                  ),
              ],
            ),
    );
  }
}

class SettingsView extends StatelessWidget {
  const SettingsView({
    super.key,
    required this.dark,
    required this.offline,
    required this.onDark,
    required this.onOffline,
    required this.onSignOut,
  });

  final bool dark;
  final bool offline;
  final void Function(bool on) onDark;
  final void Function(bool on) onOffline;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    Metrics.build('SettingsView');
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          SwitchListTile(
            key: K.darkMode,
            title: const Text('Dark mode'),
            value: dark,
            onChanged: onDark,
          ),
          SwitchListTile(
            key: K.offlineMode,
            title: const Text('Simulate offline'),
            value: offline,
            onChanged: onOffline,
          ),
          ListTile(
            key: K.signOut,
            title: const Text('Sign out'),
            onTap: onSignOut,
          ),
        ],
      ),
    );
  }
}

ThemeData themeFor(bool dark) => ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: Colors.teal,
    brightness: dark ? Brightness.dark : Brightness.light,
  ),
);
