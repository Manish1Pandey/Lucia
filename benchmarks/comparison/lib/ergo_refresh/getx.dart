import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';

import 'common.dart';

class OrdersController extends GetxController with StateMixin<List<Order>> {
  @override
  void onInit() {
    super.onInit();
    unawaited(load());
  }

  Future<void> load() async {
    try {
      change(await fetchOrders(), status: RxStatus.success());
    } catch (e) {
      change(state, status: RxStatus.error('$e'));
    }
  }
}

class GetxOrders extends StatelessWidget {
  const GetxOrders({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.put(OrdersController());
    return RefreshIndicator(
      onRefresh: c.load,
      child: c.obx(
        (orders) => OrderList(orders!),
        onLoading: const Spinner(),
        onError: (e) => Text('$e'),
      ),
    );
  }
}
