// The shop app, Lucia version: stores + screen wiring.
import 'dart:io';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/file_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/backend.dart';
import '../shared/models.dart';
import '../shared/views.dart';

// ---------------------------------------------------------------- stores

class SettingsStore extends Store<({bool dark, bool offline})>
    with Persist<({bool dark, bool offline})> {
  SettingsStore(this.backend) : super((dark: false, offline: false)) {
    effect(() => backend.offline = state.offline);
  }

  final Backend backend;

  void dark(bool on) => set((dark: on, offline: state.offline));
  void offline(bool on) => set((dark: state.dark, offline: on));

  @override
  String get persistKey => 'settings';
  @override
  Object? toJson(({bool dark, bool offline}) s) => {
    'dark': s.dark,
    'offline': s.offline,
  };
  @override
  ({bool dark, bool offline}) fromJson(Object? json) {
    final m = json! as Map;
    return (dark: m['dark'] as bool, offline: m['offline'] as bool);
  }
}

class AuthStore extends Store<User?> {
  AuthStore(this.backend) : super(null);

  final Backend backend;
  final request = Mutation<User>();

  Future<void> logIn(String email, String password) => request.run(() async {
    final user = await backend.logIn(email, password);
    set(user);
    return user;
  });

  void signOut() {
    request.reset();
    set(null);
  }
}

class ProductCache extends Store<List<Product>> with Persist<List<Product>> {
  ProductCache() : super(const []);

  void save(List<Product> items) => set(items);

  @override
  String get persistKey => 'productCache';
  @override
  Object? toJson(List<Product> s) => [for (final p in s) p.toJson()];
  @override
  List<Product> fromJson(Object? json) => [
    for (final p in json! as List) Product.fromJson((p as Map).cast()),
  ];
}

typedef Catalog = ({
  String query,
  List<Product> items,
  int nextPage,
  bool hasMore,
  bool loading,
  String? error,
  bool offline,
});

class CatalogStore extends Store<Catalog> {
  CatalogStore(this.backend, this.cache)
    : super((
        query: '',
        items: const [],
        nextPage: 0,
        hasMore: true,
        loading: false,
        error: null,
        offline: false,
      )) {
    loadMore();
  }

  final Backend backend;
  final ProductCache cache;

  Future<void> loadMore() => droppable(
    loadMore,
    () => _load(state.query, state.nextPage, state.items),
  );

  Future<void> search(String query) => debounced(
    search,
    const Duration(milliseconds: 300),
    () => _load(query, 0, const []),
  );

  Future<void> refresh() =>
      restartable(search, () => _load(state.query, 0, const []));

  Future<void> _load(String query, int page, List<Product> before) async {
    set((
      query: query,
      items: before,
      nextPage: page,
      hasMore: true,
      loading: true,
      error: null,
      offline: false,
    ));
    try {
      final result = await backend.page(page, query: query);
      final items = [...before, ...result.items];
      if (query.isEmpty) cache.save(items);
      set((
        query: query,
        items: items,
        nextPage: page + 1,
        hasMore: result.hasMore,
        loading: false,
        error: null,
        offline: false,
      ));
    } catch (error) {
      final useCache =
          query.isEmpty && before.isEmpty && cache.state.isNotEmpty;
      set((
        query: query,
        items: useCache ? cache.state : before,
        nextPage: page,
        hasMore: false,
        loading: false,
        error: '$error',
        offline: useCache,
      ));
    }
  }
}

class ProductStore extends AsyncStore<Product> {
  ProductStore(this.id, this.backend) {
    load(() => backend.product(id));
  }

  final int id;
  final Backend backend;
}

class LikesStore extends Store<Set<int>> {
  LikesStore() : super(const {});
  void toggle(int id) =>
      set(state.contains(id) ? ({...state}..remove(id)) : {...state, id});
}

class CartStore extends Store<List<CartLine>> {
  CartStore() : super(const []);

  late final total = Derived(() => state.fold(0, (sum, l) => sum + l.cents));
  late final count = Derived(() => state.fold(0, (sum, l) => sum + l.qty));

  void add(Product p) {
    final i = state.indexWhere((l) => l.product == p);
    if (i < 0) return set([...state, CartLine(p, 1)]);
    set([for (final l in state) l.product == p ? CartLine(p, l.qty + 1) : l]);
  }

  void remove(Product p) => set([
    for (final l in state)
      if (l.product != p) l else if (l.qty > 1) CartLine(p, l.qty - 1),
  ]);

  void clear() => set(const []);
}

class OrdersStore extends Store<List<Order>> with Persist<List<Order>> {
  OrdersStore() : super(const []);

  void add(Order order) => set([...state, order]);

  @override
  String get persistKey => 'orders';
  @override
  Object? toJson(List<Order> s) => [for (final o in s) o.toJson()];
  @override
  List<Order> fromJson(Object? json) => [
    for (final o in json! as List) Order.fromJson((o as Map).cast()),
  ];
}

class CheckoutStore extends Store<String?> {
  CheckoutStore(this.backend, this.cart, this.orders) : super(null);

  final Backend backend;
  final CartStore cart;
  final OrdersStore orders;
  final payment = Mutation<Order>();

  Future<Order?> pay(String address, String card) async {
    if (address.trim().isEmpty) {
      set('Enter an address');
      return null;
    }
    set(null);
    await payment.run(() async {
      final receipt = await backend.pay(cart.total.state, card);
      final order = Order(
        id: orders.state.length + 1,
        lines: cart.state,
        address: address.trim(),
        receipt: receipt,
      );
      orders.add(order);
      cart.clear();
      return order;
    });
    return switch (payment.state) {
      AsyncData(:final value) => value,
      _ => null,
    };
  }
}

// ---------------------------------------------------------------- app

Future<Widget> buildLuciaApp(Backend backend, Directory storage) async {
  Lucia.storage = await FileStorage.open(storage);
  return Scope.value(
    values: [backend],
    child: Scope(
      create: [
        () => SettingsStore(Scope.read()),
        () => AuthStore(Scope.read()),
        ProductCache.new,
        LikesStore.new,
        CartStore.new,
        OrdersStore.new,
      ],
      child: const LuciaShop(),
    ),
  );
}

class LuciaShop extends StatelessWidget {
  const LuciaShop({super.key});

  @override
  Widget build(BuildContext context) => Watch(
    (context) => MaterialApp(
      theme: themeFor(context.of<SettingsStore>().select((s) => s.dark)),
      home: Watch(
        (context) => context.of<AuthStore>().state == null
            ? const LoginScreen()
            : const HomeScreen(),
      ),
    ),
  );
}

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) => Watch((context) {
    final auth = context.of<AuthStore>();
    return LoginView(
      busy: auth.request.isRunning,
      error: switch (auth.request.state) {
        AsyncError(:final error) => '$error',
        _ => null,
      },
      onSubmit: auth.logIn,
    );
  });
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => Scope(
    create: [() => CatalogStore(Scope.read(), Scope.read())],
    child: Builder(
      builder: (context) {
        final catalog = context.of<CatalogStore>();
        return HomeView(
          onSearch: catalog.search,
          onCart: () => _push(context, const CartScreen()),
          onOrders: () => _push(context, const OrdersScreen()),
          onSettings: () => _push(context, const SettingsScreen()),
          cartCount: Watch(
            (context) => CartBadge(context.of<CartStore>().count.state),
          ),
          list: Watch((context) {
            final s = catalog.state;
            return ProductListView(
              items: s.items,
              hasMore: s.hasMore,
              loading: s.loading,
              error: s.error,
              offline: s.offline,
              onLoadMore: catalog.loadMore,
              onRefresh: catalog.refresh,
              onOpen: (p) => _push(context, DetailScreen(p.id)),
            );
          }),
        );
      },
    ),
  );
}

class DetailScreen extends StatelessWidget {
  const DetailScreen(this.id, {super.key});

  final int id;

  @override
  Widget build(BuildContext context) => Scope(
    create: [() => ProductStore(id, Scope.read())],
    child: Watch((context) {
      final product = context.of<ProductStore>().state;
      final likes = context.of<LikesStore>();
      return DetailView(
        product: product.data,
        error: product is AsyncError<Product> ? '${product.error}' : null,
        liked: likes.state.contains(id),
        onLike: () => likes.toggle(id),
        onAdd: () => context.of<CartStore>().add(product.data!),
      );
    }),
  );
}

class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) => Watch((context) {
    final cart = context.of<CartStore>();
    return CartView(
      lines: cart.state,
      total: cart.total.state,
      onInc: cart.add,
      onDec: cart.remove,
      onCheckout: () => _push(context, const CheckoutScreen()),
    );
  });
}

class CheckoutScreen extends StatelessWidget {
  const CheckoutScreen({super.key});

  @override
  Widget build(BuildContext context) => Scope(
    create: [() => CheckoutStore(Scope.read(), Scope.read(), Scope.read())],
    child: Watch((context) {
      final checkout = context.of<CheckoutStore>();
      return CheckoutView(
        total: context.of<CartStore>().total.state,
        busy: checkout.payment.isRunning,
        error:
            checkout.state ??
            switch (checkout.payment.state) {
              AsyncError(:final error) => '$error',
              _ => null,
            },
        onPay: (address, card) async {
          final order = await checkout.pay(address, card);
          if (order != null && context.mounted) {
            await Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => ConfirmationView(
                  order: order,
                  onDone: () =>
                      Navigator.of(context).popUntil((r) => r.isFirst),
                ),
              ),
            );
          }
        },
      );
    }),
  );
}

class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      Watch((context) => OrdersView(orders: context.of<OrdersStore>().state));
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => Watch((context) {
    final settings = context.of<SettingsStore>();
    return SettingsView(
      dark: settings.state.dark,
      offline: settings.state.offline,
      onDark: settings.dark,
      onOffline: settings.offline,
      onSignOut: () {
        Navigator.of(context).popUntil((r) => r.isFirst);
        context.of<CartStore>().clear();
        context.of<AuthStore>().signOut();
      },
    );
  });
}

Future<void> _push(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
