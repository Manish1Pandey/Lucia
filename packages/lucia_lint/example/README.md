<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../../doc/assets/masks/lucia_lint-dark.png">
    <img src="../../../doc/assets/masks/lucia_lint-light.png" alt="Lucia" width="160">
  </picture>
</p>

# lucia_lint example

Add the plugin to the `analysis_options.yaml` of an app that uses Lucia:

```yaml
plugins:
  lucia_lint: ^0.8.0
  # Optional, the compile-time form of ActionRule.required:
  #   diagnostics:
  #     lucia_change_outside_action: true
```

Restart the analysis server (or your IDE). The editor now flags code like
this:

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class TodoStore extends Store<List<String>> {
  TodoStore() : super(const []);

  // lucia_state_mutated: the list changes but nothing is notified.
  // Quick fix: set([...state, title])
  void add(String title) => state.add(title);
}

class TodoScreen extends StatelessWidget {
  const TodoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // lucia_scope_read_outside_factory: Scope.read() only works while a
    // Scope factory runs; use context.of<TodoStore>() here.
    final todos = Scope.read<TodoStore>();
    return Text('${todos.state.length}');
  }
}
```

Run `dart analyze` to see the same diagnostics on the command line.
