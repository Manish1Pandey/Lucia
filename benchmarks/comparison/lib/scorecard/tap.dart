import 'package:flutter/widgets.dart';

/// A plain tappable label, shared by all sides of task 8.
Widget tap(String label, void Function() onTap) =>
    GestureDetector(onTap: onTap, child: Text(label));
