// provider README FAQ "The devtool only shows Instance of MyClass" (both snippets)
import 'package:flutter/foundation.dart';
class MyClass with DiagnosticableTreeMixin {
  MyClass({this.a, this.b});

  final int a;
  final String b;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(IntProperty('a', a));
    properties.add(StringProperty('b', b));
  }
}
class MyClass2 with DiagnosticableTreeMixin {
  MyClass2({this.a, this.b});

  final int a;
  final String b;

  @override
  String toString() {
    return '$runtimeType(a: $a, b: $b)';
  }
}
