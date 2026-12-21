// Shared by both apps: plain immutable models with JSON for persistence.

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.cents,
    required this.description,
  });

  factory Product.fromJson(Map<String, Object?> json) => Product(
    id: json['id']! as int,
    name: json['name']! as String,
    cents: json['cents']! as int,
    description: json['description']! as String,
  );

  final int id;
  final String name;
  final int cents;
  final String description;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'cents': cents,
    'description': description,
  };

  @override
  bool operator ==(Object other) => other is Product && other.id == id;

  @override
  int get hashCode => id;
}

class CartLine {
  const CartLine(this.product, this.qty);

  factory CartLine.fromJson(Map<String, Object?> json) => CartLine(
    Product.fromJson((json['product']! as Map).cast()),
    json['qty']! as int,
  );

  final Product product;
  final int qty;

  int get cents => product.cents * qty;

  Map<String, Object?> toJson() => {'product': product.toJson(), 'qty': qty};
}

class Order {
  const Order({
    required this.id,
    required this.lines,
    required this.address,
    required this.receipt,
  });

  factory Order.fromJson(Map<String, Object?> json) => Order(
    id: json['id']! as int,
    lines: [
      for (final l in json['lines']! as List)
        CartLine.fromJson((l as Map).cast()),
    ],
    address: json['address']! as String,
    receipt: json['receipt']! as String,
  );

  final int id;
  final List<CartLine> lines;
  final String address;
  final String receipt;

  int get cents => lines.fold(0, (sum, l) => sum + l.cents);

  Map<String, Object?> toJson() => {
    'id': id,
    'lines': [for (final l in lines) l.toJson()],
    'address': address,
    'receipt': receipt,
  };
}

typedef User = ({String email, String name});

typedef ProductPage = ({List<Product> items, bool hasMore});

String money(int cents) => '\$${(cents / 100).toStringAsFixed(2)}';
