import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../api.dart';

class PayController extends GetxController {
  PayController(this.api);
  final Api api;
  final status = Rxn<RxStatus>();

  Future<void> pay() async {
    if (status.value?.isLoading ?? false) return;
    status.value = RxStatus.loading();
    try {
      await api.pay();
      status.value = RxStatus.success();
    } catch (e) {
      status.value = RxStatus.error('$e');
    }
  }
}

Widget payView(Api api) {
  final c = Get.put(PayController(api));
  return Obx(() {
    final s = c.status.value;
    if (s == null)
      return GestureDetector(onTap: c.pay, child: const Text('Pay'));
    if (s.isLoading) return const Text('Paying');
    if (s.isError) return Text('Failed: ${s.errorMessage}');
    return const Text('Paid');
  });
}
