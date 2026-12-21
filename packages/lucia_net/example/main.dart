// Typed JSON over a swappable transport: `dart run example/main.dart`.
// ignore_for_file: avoid_print
//
// This example answers from a FakeTransport so it runs offline; leave out
// `transport:` to use the built-in HttpTransport.
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';

/// The response model.
class User {
  User(this.name);

  factory User.fromJson(Map<String, dynamic> json) =>
      User(json['name'] as String);

  final String name;
}

Future<void> main() async {
  final fake = FakeTransport()
    ..on('GET', '/v1/me', (_) => FakeResponse.json({'name': 'Ana'}));
  final net = Net(baseUrl: 'https://api.example.com/v1', transport: fake);

  final me = await net.get('/me', as: User.fromJson);
  print('Signed in as ${me.name}');

  net.close();
}
