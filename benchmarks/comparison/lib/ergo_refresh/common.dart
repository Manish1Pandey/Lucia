// Pull-to-refresh that keeps the list on screen: shared parts, not counted.
import 'package:material_ui/material_ui.dart';

class Order {
  const Order(this.id);
  final int id;
}

Future<List<Order>> fetchOrders() async => const [Order(1), Order(2)];

class OrderList extends StatelessWidget {
  const OrderList(this.orders, {super.key});
  final List<Order> orders;

  @override
  Widget build(BuildContext context) =>
      ListView(children: [for (final o in orders) Text('Order ${o.id}')]);
}

class Spinner extends StatelessWidget {
  const Spinner({super.key});

  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator());
}
