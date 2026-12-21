import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'common.dart';

class Orders extends ChangeNotifier {
  Orders() {
    unawaited(load());
  }

  List<Order>? list;
  Object? error;

  Future<void> load() async {
    try {
      list = await fetchOrders();
      error = null;
    } catch (e) {
      error = e;
    }
    notifyListeners();
  }
}

class ProviderOrders extends StatelessWidget {
  const ProviderOrders({super.key});

  @override
  Widget build(BuildContext context) {
    final o = context.watch<Orders>();
    return RefreshIndicator(
      onRefresh: o.load,
      child: o.error != null
          ? Text('${o.error}')
          : o.list == null
          ? const Spinner()
          : OrderList(o.list!),
    );
  }
}

// At the root, once: ChangeNotifierProvider(create: (_) => Orders(), ...)
