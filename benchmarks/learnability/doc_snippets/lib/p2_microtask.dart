// provider README FAQ "I use ChangeNotifier, and I have an exception when I update it"
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
class MyNotifier with ChangeNotifier {
  MyNotifier() {
    _fetchSomething();
  }
  Future<void> _fetchSomething() async {}
  void fetchSomething(Object v) {}
}
class W extends StatefulWidget { const W({super.key}); @override State<W> createState() => _S(); }
class _S extends State<W> {
  final someValue = 1;
  @override
  initState() {
    super.initState();
    Future.microtask(() =>
      context.read<MyNotifier>().fetchSomething(someValue);
    );
  }
  @override Widget build(BuildContext context) => const SizedBox();
}
