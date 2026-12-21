import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

import '../api.dart';

class Orders extends AsyncStore<List<String>> {
  Orders(Api api) {
    load(api.fetchOrders);
  }
}

Widget ordersView(Api api) => Scope.watch(
  () => Orders(api),
  (o) => o.state.when(
    loading: () => const Text('Loading'),
    error: (e) => Text('Error: $e'),
    empty: () => const Text('No orders'),
    data: (orders) => Text(orders.join(', ')),
  ),
);
