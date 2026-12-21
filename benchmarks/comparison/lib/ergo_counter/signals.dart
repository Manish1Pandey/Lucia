import 'package:material_ui/material_ui.dart';
import 'package:signals_flutter/signals_flutter.dart';

class SignalsCounter extends SignalStatefulWidget {
  const SignalsCounter({super.key});

  @override
  State<SignalsCounter> createState() => _SignalsCounterState();
}

class _SignalsCounterState extends State<SignalsCounter> {
  final count = signal(0);

  @override
  void dispose() {
    count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => count.value++,
    child: Text('Tapped ${count.value} times'),
  );
}
