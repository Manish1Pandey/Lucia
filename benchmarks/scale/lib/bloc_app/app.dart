// The shop app, BLoC version: blocs/cubits + screen wiring, written the
// way the flutter_bloc docs recommend.
import 'dart:io';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stream_transform/stream_transform.dart';

import '../shared/backend.dart';
import '../shared/models.dart';
import '../shared/views.dart';

// ---------------------------------------------------------------- settings

typedef Settings = ({bool dark, bool offline});

class SettingsCubit extends HydratedCubit<Settings> {
  SettingsCubit(this.backend) : super((dark: false, offline: false)) {
    backend.offline = state.offline;
  }

  final Backend backend;

  void dark(bool on) => emit((dark: on, offline: state.offline));
  void offline(bool on) => emit((dark: state.dark, offline: on));

  @override
  void onChange(Change<Settings> change) {
    super.onChange(change);
    backend.offline = change.nextState.offline;
  }

  @override
  Settings? fromJson(Map<String, dynamic> json) =>
      (dark: json['dark'] as bool, offline: json['offline'] as bool);

  @override
  Map<String, dynamic>? toJson(Settings state) => {
    'dark': state.dark,
    'offline': state.offline,
  };
}

// ---------------------------------------------------------------- auth

typedef AuthState = ({User? user, bool busy, String? error});

class AuthCubit extends Cubit<AuthState> {
  AuthCubit(this.backend) : super((user: null, busy: false, error: null));

  final Backend backend;

  Future<void> logIn(String email, String password) async {
    if (state.busy) return;
    emit((user: null, busy: true, error: null));
    try {
      final user = await backend.logIn(email, password);
      emit((user: user, busy: false, error: null));
    } catch (error) {
      emit((user: null, busy: false, error: '$error'));
    }
  }

  void signOut() => emit((user: null, busy: false, error: null));
}

// ---------------------------------------------------------------- catalog

class ProductCacheCubit extends HydratedCubit<List<Product>> {
  ProductCacheCubit() : super(const []);

  void save(List<Product> items) => emit(items);

  @override
  List<Product>? fromJson(Map<String, dynamic> json) => [
    for (final p in json['items'] as List) Product.fromJson((p as Map).cast()),
  ];

  @override
  Map<String, dynamic>? toJson(List<Product> state) => {
    'items': [for (final p in state) p.toJson()],
  };
}

sealed class CatalogEvent {}

final class CatalogLoadMore extends CatalogEvent {}

final class CatalogSearch extends CatalogEvent {
  CatalogSearch(this.query);
  final String query;
}

final class CatalogRefresh extends CatalogEvent {}

typedef Catalog = ({
  String query,
  List<Product> items,
  int nextPage,
  bool hasMore,
  bool loading,
  String? error,
  bool offline,
});

class CatalogBloc extends Bloc<CatalogEvent, Catalog> {
  CatalogBloc(this.backend, this.cache)
    : super((
        query: '',
        items: const [],
        nextPage: 0,
        hasMore: true,
        loading: false,
        error: null,
        offline: false,
      )) {
    on<CatalogLoadMore>(
      (event, emit) => _load(emit, state.query, state.nextPage, state.items),
      transformer: droppable(),
    );
    on<CatalogSearch>(
      (event, emit) => _load(emit, event.query, 0, const []),
      transformer: _debounceRestartable(),
    );
    on<CatalogRefresh>(
      (event, emit) => _load(emit, state.query, 0, const []),
      transformer: restartable(),
    );
    add(CatalogLoadMore());
  }

  final Backend backend;
  final ProductCacheCubit cache;

  Future<void> _load(
    Emitter<Catalog> emit,
    String query,
    int page,
    List<Product> before,
  ) async {
    emit((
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
      emit((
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
      emit((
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

EventTransformer<E> _debounceRestartable<E>() =>
    (events, mapper) =>
        events.debounce(const Duration(milliseconds: 300)).switchMap(mapper);

// ---------------------------------------------------------------- product

typedef ProductState = ({Product? product, String? error});

class ProductCubit extends Cubit<ProductState> {
  ProductCubit(this.id, this.backend) : super((product: null, error: null)) {
    _load();
  }

  final int id;
  final Backend backend;

  Future<void> _load() async {
    try {
      final product = await backend.product(id);
      if (!isClosed) emit((product: product, error: null));
    } catch (error) {
      if (!isClosed) emit((product: null, error: '$error'));
    }
  }
}

class LikesCubit extends Cubit<Set<int>> {
  LikesCubit() : super(const {});
  void toggle(int id) =>
      emit(state.contains(id) ? ({...state}..remove(id)) : {...state, id});
}

// ---------------------------------------------------------------- cart

class CartCubit extends Cubit<List<CartLine>> {
  CartCubit() : super(const []);

  int get total => state.fold(0, (sum, l) => sum + l.cents);

  void add(Product p) {
    final i = state.indexWhere((l) => l.product == p);
    if (i < 0) return emit([...state, CartLine(p, 1)]);
    emit([for (final l in state) l.product == p ? CartLine(p, l.qty + 1) : l]);
  }

  void remove(Product p) => emit([
    for (final l in state)
      if (l.product != p) l else if (l.qty > 1) CartLine(p, l.qty - 1),
  ]);

  void clear() => emit(const []);
}

int cartCount(List<CartLine> lines) => lines.fold(0, (sum, l) => sum + l.qty);

int cartTotal(List<CartLine> lines) => lines.fold(0, (sum, l) => sum + l.cents);

// ---------------------------------------------------------------- orders

class OrdersCubit extends HydratedCubit<List<Order>> {
  OrdersCubit() : super(const []);

  void add(Order order) => emit([...state, order]);

  @override
  List<Order>? fromJson(Map<String, dynamic> json) => [
    for (final o in json['orders'] as List) Order.fromJson((o as Map).cast()),
  ];

  @override
  Map<String, dynamic>? toJson(List<Order> state) => {
    'orders': [for (final o in state) o.toJson()],
  };
}

// ---------------------------------------------------------------- checkout

typedef CheckoutState = ({bool busy, String? error, Order? order});

class CheckoutCubit extends Cubit<CheckoutState> {
  CheckoutCubit(this.backend, this.cart, this.orders)
    : super((busy: false, error: null, order: null));

  final Backend backend;
  final CartCubit cart;
  final OrdersCubit orders;

  Future<void> pay(String address, String card) async {
    if (state.busy) return;
    if (address.trim().isEmpty) {
      return emit((busy: false, error: 'Enter an address', order: null));
    }
    emit((busy: true, error: null, order: null));
    try {
      final receipt = await backend.pay(cart.total, card);
      final order = Order(
        id: orders.state.length + 1,
        lines: cart.state,
        address: address.trim(),
        receipt: receipt,
      );
      orders.add(order);
      cart.clear();
      emit((busy: false, error: null, order: order));
    } catch (error) {
      emit((busy: false, error: '$error', order: null));
    }
  }
}

// ---------------------------------------------------------------- app

Future<Widget> buildBlocApp(Backend backend, Directory storage) async {
  HydratedBloc.storage = await HydratedStorage.build(
    storageDirectory: HydratedStorageDirectory(storage.path),
  );
  return RepositoryProvider.value(
    value: backend,
    child: MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => SettingsCubit(backend)),
        BlocProvider(create: (_) => AuthCubit(backend)),
        BlocProvider(create: (_) => ProductCacheCubit()),
        BlocProvider(create: (_) => LikesCubit()),
        BlocProvider(create: (_) => CartCubit()),
        BlocProvider(create: (_) => OrdersCubit()),
      ],
      child: const BlocShop(),
    ),
  );
}

class BlocShop extends StatelessWidget {
  const BlocShop({super.key});

  @override
  Widget build(BuildContext context) =>
      BlocSelector<SettingsCubit, Settings, bool>(
        selector: (s) => s.dark,
        builder: (context, dark) => MaterialApp(
          theme: themeFor(dark),
          home: BlocSelector<AuthCubit, AuthState, bool>(
            selector: (s) => s.user != null,
            builder: (context, signedIn) =>
                signedIn ? const HomeScreen() : const LoginScreen(),
          ),
        ),
      );
}

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<AuthCubit, AuthState>(
    builder: (context, auth) => LoginView(
      busy: auth.busy,
      error: auth.error,
      onSubmit: context.read<AuthCubit>().logIn,
    ),
  );
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        CatalogBloc(context.read<Backend>(), context.read<ProductCacheCubit>()),
    child: Builder(
      builder: (context) => HomeView(
        onSearch: (q) => context.read<CatalogBloc>().add(CatalogSearch(q)),
        onCart: () => _push(context, const CartScreen()),
        onOrders: () => _push(context, const OrdersScreen()),
        onSettings: () => _push(context, const SettingsScreen()),
        cartCount: BlocSelector<CartCubit, List<CartLine>, int>(
          selector: cartCount,
          builder: (context, count) => CartBadge(count),
        ),
        list: BlocBuilder<CatalogBloc, Catalog>(
          builder: (context, s) => ProductListView(
            items: s.items,
            hasMore: s.hasMore,
            loading: s.loading,
            error: s.error,
            offline: s.offline,
            onLoadMore: () =>
                context.read<CatalogBloc>().add(CatalogLoadMore()),
            onRefresh: () async {
              final bloc = context.read<CatalogBloc>()..add(CatalogRefresh());
              await bloc.stream.firstWhere((s) => !s.loading);
            },
            onOpen: (p) => _push(context, DetailScreen(p.id)),
          ),
        ),
      ),
    ),
  );
}

class DetailScreen extends StatelessWidget {
  const DetailScreen(this.id, {super.key});

  final int id;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => ProductCubit(id, context.read<Backend>()),
    child: BlocBuilder<ProductCubit, ProductState>(
      builder: (context, product) => BlocBuilder<LikesCubit, Set<int>>(
        builder: (context, likes) => DetailView(
          product: product.product,
          error: product.error,
          liked: likes.contains(id),
          onLike: () => context.read<LikesCubit>().toggle(id),
          onAdd: () => context.read<CartCubit>().add(product.product!),
        ),
      ),
    ),
  );
}

class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<CartCubit, List<CartLine>>(
    builder: (context, lines) => CartView(
      lines: lines,
      total: cartTotal(lines),
      onInc: context.read<CartCubit>().add,
      onDec: context.read<CartCubit>().remove,
      onCheckout: () => _push(context, const CheckoutScreen()),
    ),
  );
}

class CheckoutScreen extends StatelessWidget {
  const CheckoutScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => CheckoutCubit(
      context.read<Backend>(),
      context.read<CartCubit>(),
      context.read<OrdersCubit>(),
    ),
    child: BlocConsumer<CheckoutCubit, CheckoutState>(
      listenWhen: (previous, next) =>
          previous.order == null && next.order != null,
      listener: (context, s) => Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ConfirmationView(
            order: s.order!,
            onDone: () => Navigator.of(context).popUntil((r) => r.isFirst),
          ),
        ),
      ),
      builder: (context, s) => BlocSelector<CartCubit, List<CartLine>, int>(
        selector: cartTotal,
        builder: (context, total) => CheckoutView(
          total: total,
          busy: s.busy,
          error: s.error,
          onPay: context.read<CheckoutCubit>().pay,
        ),
      ),
    ),
  );
}

class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<OrdersCubit, List<Order>>(
    builder: (context, orders) => OrdersView(orders: orders),
  );
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<SettingsCubit, Settings>(
    builder: (context, s) => SettingsView(
      dark: s.dark,
      offline: s.offline,
      onDark: context.read<SettingsCubit>().dark,
      onOffline: context.read<SettingsCubit>().offline,
      onSignOut: () {
        Navigator.of(context).popUntil((r) => r.isFirst);
        context.read<CartCubit>().clear();
        context.read<AuthCubit>().signOut();
      },
    ),
  );
}

Future<void> _push(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
