import 'package:material_ui/material_ui.dart';
import 'package:signals_flutter/signals_flutter.dart';

import 'common.dart';

final orders = futureSignal(fetchOrders);

class SignalsOrders extends SignalWidget {
  const SignalsOrders({super.key});

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: orders.refresh,
    child: orders.value.map(
      loading: () => const Spinner(),
      error: (Object e) => Text('$e'),
      data: OrderList.new,
    ),
  );
}
