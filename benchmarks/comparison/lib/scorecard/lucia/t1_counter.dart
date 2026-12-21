import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class Counter {
  final count = 0.cell;
  void increment() => count.value++;
}

Widget counterView() => Scope.watch(
  Counter.new,
  (c) => GestureDetector(onTap: c.increment, child: Text('Clicks: ${c.count}')),
);
