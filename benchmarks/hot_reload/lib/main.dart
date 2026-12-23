// Row 19 harness app: inline Derived formulas that tool/drive.py edits
// and hot reloads. Every build prints a VALUES line the driver reads.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

final count = Cell(5);
final doubled = Derived(() => count.state * 2);

class Cart extends Store<int> {
  Cart() : super(3);
  late final total = Derived(() => state * 10);
  void add() => set(state + 1);
}

final cart = Cart();

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Watch((context) {
      final line = 'VALUES ${doubled.state} ${cart.total.state} ${count.state}';
      debugPrint(line);
      return Center(child: Text(line));
    }),
  );
}
