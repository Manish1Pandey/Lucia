import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

final count = 0.cell;

void main() => runApp(const CounterApp());

class CounterApp extends StatelessWidget {
  const CounterApp({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Column(
      children: [
        Watch((context) => Text('Count: ${count.value}')),
        GestureDetector(
          onTap: () => count.value++,
          child: const Text('Add one'),
        ),
      ],
    ),
  );
}
