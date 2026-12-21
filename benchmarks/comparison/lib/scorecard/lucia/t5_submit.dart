import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

import '../api.dart';

Widget payView(Api api) => Scope.watch(
  Mutation<void>.new,
  (pay) => switch (pay.state) {
    null => GestureDetector(
      onTap: () => pay.run(api.pay),
      child: const Text('Pay'),
    ),
    AsyncLoading() => const Text('Paying'),
    AsyncError(:final error) => Text('Failed: $error'),
    AsyncData() => const Text('Paid'),
  },
);
