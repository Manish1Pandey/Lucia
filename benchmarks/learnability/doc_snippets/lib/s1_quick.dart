import 'package:flutter/material.dart';
import 'package:signals/signals_flutter.dart';

final counter = signal(0);

class CounterWidget extends SignalWidget {
  const CounterWidget({super.key});

  @override
  Widget build(BuildContext context) {
    // Accessing .value implicitly tracks and rebuilds this widget on change:
    return ElevatedButton(
      onPressed: () => counter.value++,
      child: Text('Count: ${counter.value}'),
    );
  }
}
