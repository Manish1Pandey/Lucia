import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

class Controller extends GetxController {
  var count = 0.obs;
  void increment() => count++;
}

Widget counterView() {
  final c = Get.put(Controller());
  return GestureDetector(
    onTap: c.increment,
    child: Obx(() => Text('Clicks: ${c.count}')),
  );
}
