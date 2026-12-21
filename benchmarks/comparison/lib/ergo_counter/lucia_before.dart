import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class LuciaCounter extends WatchStatefulWidget {
  const LuciaCounter({super.key});

  @override
  State<LuciaCounter> createState() => _LuciaCounterState();
}

class _LuciaCounterState extends State<LuciaCounter> with CellsState {
  late final count = cell(0);

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => count.value++,
    child: Text('Tapped ${count.value} times'),
  );
}
