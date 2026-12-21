import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget luciaCounter() => CellBuilder(
  0,
  (context, count) => TextButton(
    onPressed: () => count.value++,
    child: Text('Tapped ${count.value} times'),
  ),
);
