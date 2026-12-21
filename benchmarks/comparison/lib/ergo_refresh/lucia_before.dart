import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

import 'common.dart';

final orders = AsyncCell<List<Order>>()..load(fetchOrders);

class LuciaOrdersBefore extends WatchWidget {
  const LuciaOrdersBefore({super.key});

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: orders.reload,
    child: orders.state.when(
      loading: () => const Spinner(),
      error: (e) => Text('$e'),
      data: OrderList.new,
      keepData: true,
    ),
  );
}
