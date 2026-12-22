// provider README FAQ "exception when obtaining Providers inside initState"
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
class Value {}
class Foo { Value get value => Value(); }
class W extends StatefulWidget { const W({super.key}); @override State<W> createState() => _S(); }
class _S extends State<W> {
Value value;

Widget build(BuildContext context) {
  final value = context.watch<Foo>().value;
  if (value != this.value) {
    this.value = value;
    print(value);
  }
}
}
