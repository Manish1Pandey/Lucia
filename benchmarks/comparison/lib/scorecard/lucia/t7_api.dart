import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_net/lucia_net.dart';

import '../user.dart';

class Me extends AsyncStore<User> {
  Me(Net net) {
    load(() => net.get('/me', as: User.fromJson));
  }
}

Widget meView(String baseUrl, String token) => Scope.watch(
  () => Me(
    Net(
      baseUrl: baseUrl,
      interceptors: [AuthInterceptor(token: () => token)],
    ),
  ),
  (me) => me.state.when(
    loading: () => const Text('Loading'),
    error: (e) => const Text('Error'),
    data: (user) => Text(user.name),
  ),
);
