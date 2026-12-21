// Shared by all four implementations and NOT counted in their line counts:
// the product model, the fake API, the search field and the build counter.
import 'package:flutter/widgets.dart';

class Product {
  const Product(this.id, this.name, this.price);
  final String id;
  final String name;
  final int price;
}

const catalog = [
  Product('apple', 'Apple', 30),
  Product('apricot', 'Apricot', 45),
  Product('banana', 'Banana', 10),
  Product('cherry', 'Cherry', 80),
  Product('grape', 'Grape', 55),
  Product('mango', 'Mango', 60),
  Product('peach', 'Peach', 40),
  Product('pear', 'Pear', 35),
  Product('pineapple', 'Pineapple', 90),
  Product('plum', 'Plum', 25),
];

/// Answers after 100 ms, or 500 ms for the query "slow" (to test that a late,
/// stale answer never overwrites a newer one).
/// [latency] replaces the 100 ms for every query (stress case B).
class FakeApi {
  FakeApi({this.latency});

  final Duration? latency;
  int calls = 0;
  bool fail = false;

  Future<List<Product>> search(String query) async {
    calls++;
    final slow = query == 'slow';
    await Future<void>.delayed(
      latency ?? Duration(milliseconds: slow ? 500 : 100),
    );
    if (fail) throw Exception('offline');
    final q = query.toLowerCase();
    return [
      for (final p in catalog)
        if (p.name.toLowerCase().contains(q)) p,
    ];
  }
}

/// Counts builds per widget kind: results, row, badge, total.
abstract final class Builds {
  static final Map<String, int> counts = {};
  static void hit(String kind) => counts[kind] = (counts[kind] ?? 0) + 1;
  static void reset() => counts.clear();
  static int of(String kind) => counts[kind] ?? 0;
}

/// Plain text input from the widgets layer, same for everyone.
class SearchField extends StatefulWidget {
  const SearchField({super.key, required this.onChanged});
  final ValueChanged<String> onChanged;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EditableText(
    controller: _controller,
    focusNode: _focus,
    style: const TextStyle(fontSize: 14),
    cursorColor: const Color(0xFF000000),
    backgroundCursorColor: const Color(0xFF888888),
    onChanged: widget.onChanged,
  );
}

/// A tappable text, so tests can find buttons by their label.
class Button extends StatelessWidget {
  const Button(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      GestureDetector(onTap: onTap, child: Text(label));
}

/// Same app shell for everyone.
Widget app(Widget home) =>
    WidgetsApp(color: const Color(0xFFFFFFFF), builder: (_, _) => home);
