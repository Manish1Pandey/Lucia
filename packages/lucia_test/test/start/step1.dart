// ignore_for_file: avoid_print
import 'package:flutter_lucia/flutter_lucia.dart';

void main() {
  final count = 0.cell; // a box that holds the number 0
  print(count.value); // prints 0
  count.value = 5; // put 5 in the box
  print(count.value); // prints 5
}
