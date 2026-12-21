import 'package:material_ui/material_ui.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart';

class MobxCounter extends StatefulWidget {
  const MobxCounter({super.key});

  @override
  State<MobxCounter> createState() => _MobxCounterState();
}

class _MobxCounterState extends State<MobxCounter> {
  final count = Observable(0);

  @override
  Widget build(BuildContext context) => Observer(
    builder: (_) => TextButton(
      onPressed: () => runInAction(() => count.value++),
      child: Text('Tapped ${count.value} times'),
    ),
  );
}
