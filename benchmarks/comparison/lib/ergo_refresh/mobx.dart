import 'package:material_ui/material_ui.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart';

import 'common.dart';

final orders = Observable(ObservableFuture(fetchOrders()));

Future<void> refreshOrders() {
  final next = fetchOrders();
  runInAction(() => orders.value = orders.value.replace(next));
  return next;
}

class MobxOrders extends StatelessWidget {
  const MobxOrders({super.key});

  @override
  Widget build(BuildContext context) => Observer(
    builder: (_) {
      final f = orders.value;
      return RefreshIndicator(
        onRefresh: refreshOrders,
        child: f.status == FutureStatus.rejected
            ? Text('${f.error}')
            : f.value == null
            ? const Spinner()
            : OrderList(f.value!),
      );
    },
  );
}
