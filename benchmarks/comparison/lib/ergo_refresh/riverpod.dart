import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'common.dart';

final ordersProvider = FutureProvider((ref) => fetchOrders());

class RiverpodOrders extends ConsumerWidget {
  const RiverpodOrders({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => RefreshIndicator(
    onRefresh: () => ref.refresh(ordersProvider.future),
    child: ref
        .watch(ordersProvider)
        .when(
          loading: () => const Spinner(),
          error: (e, _) => Text('$e'),
          data: OrderList.new,
        ),
  );
}
