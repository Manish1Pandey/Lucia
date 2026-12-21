import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../api.dart';

class OrdersController extends GetxController with StateMixin<List<String>> {
  OrdersController(this.api);
  final Api api;

  @override
  void onInit() {
    super.onInit();
    api.fetchOrders().then(
      (orders) => change(
        orders,
        status: orders.isEmpty ? RxStatus.empty() : RxStatus.success(),
      ),
      onError: (Object e) => change(null, status: RxStatus.error('$e')),
    );
  }
}

Widget ordersView(Api api) {
  final c = Get.put(OrdersController(api));
  return c.obx(
    (orders) => Text(orders!.join(', ')),
    onLoading: const Text('Loading'),
    onError: (e) => Text('Error: $e'),
    onEmpty: const Text('No orders'),
  );
}
