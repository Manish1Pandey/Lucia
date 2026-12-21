import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

class Clock extends GetxController {
  final seconds = 0.obs;
  late final Timer _timer;

  @override
  void onInit() {
    super.onInit();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => seconds.value++);
  }

  @override
  void onClose() {
    _timer.cancel();
    super.onClose();
  }
}

Widget clockView() =>
    GetX<Clock>(init: Clock(), builder: (c) => Text('${c.seconds} s'));
