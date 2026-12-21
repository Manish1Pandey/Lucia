import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

import 'common.dart';

final orders = AsyncCell<List<Order>>()..load(fetchOrders);

class LuciaOrdersAfter extends StatelessWidget {
  const LuciaOrdersAfter({super.key});

  @override
  Widget build(BuildContext context) => AsyncRefresh(
    orders,
    loading: () => const Spinner(),
    error: (e) => Text('$e'),
    data: OrderList.new,
  );
}
