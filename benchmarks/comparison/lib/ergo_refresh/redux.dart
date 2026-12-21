import 'package:material_ui/material_ui.dart';
import 'package:flutter_redux/flutter_redux.dart';
import 'package:redux/redux.dart';

import 'common.dart';

class OrdersState {
  const OrdersState({this.orders, this.error});
  final List<Order>? orders;
  final Object? error;
}

class Loaded {
  Loaded(this.orders);
  final List<Order> orders;
}

class Failed {
  Failed(this.error);
  final Object error;
}

OrdersState reducer(OrdersState s, dynamic a) => switch (a) {
  Loaded() => OrdersState(orders: a.orders),
  Failed() => OrdersState(orders: s.orders, error: a.error),
  _ => s,
};

final store = Store<OrdersState>(reducer, initialState: const OrdersState());

Future<void> loadOrders() async {
  try {
    store.dispatch(Loaded(await fetchOrders()));
  } catch (e) {
    store.dispatch(Failed(e));
  }
}

class ReduxOrders extends StatelessWidget {
  const ReduxOrders({super.key});

  @override
  Widget build(BuildContext context) =>
      StoreConnector<OrdersState, OrdersState>(
        converter: (store) => store.state,
        builder: (context, s) => RefreshIndicator(
          onRefresh: loadOrders,
          child: s.error != null
              ? Text('${s.error}')
              : s.orders == null
              ? const Spinner()
              : OrderList(s.orders!),
        ),
      );
}

// At the root, once: StoreProvider(store: store, ...); start with loadOrders().
