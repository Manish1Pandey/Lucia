import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';

// Note: `0.obs` is made again on every parent build, so the count resets
// whenever the parent rebuilds, and the old Rx is never closed.
Widget getxCounter() => ObxValue(
  (count) => TextButton(
    onPressed: () => count.value++,
    child: Text('Tapped ${count.value} times'),
  ),
  0.obs,
);
