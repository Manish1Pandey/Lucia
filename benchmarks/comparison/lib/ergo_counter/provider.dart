import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

Widget providerCounter() => ChangeNotifierProvider(
  create: (_) => ValueNotifier(0),
  child: Consumer<ValueNotifier<int>>(
    builder: (_, count, _) => TextButton(
      onPressed: () => count.value++,
      child: Text('Tapped ${count.value} times'),
    ),
  ),
);
