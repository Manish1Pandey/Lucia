// One import for all of Lucia: a counter with a derived value.
import 'package:flutter/widgets.dart';
import 'package:lucia_prime/lucia_prime.dart';

final count = Cell(0);
final doubled = Derived(() => count.state * 2);

void main() => runApp(
  Directionality(
    textDirection: TextDirection.ltr,
    child: GestureDetector(
      onTap: () => count.set(count.state + 1),
      child: Watch((context) => Center(child: Text('${doubled.state}'))),
    ),
  ),
);
