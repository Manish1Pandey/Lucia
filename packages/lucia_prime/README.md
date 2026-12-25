<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/lucia-mask-tricolor-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="220">
  </picture>
</p>

<h1 align="center">lucia_prime</h1>

<p align="center">
  <b>All of Lucia in one dependency.</b><br>
  State, widgets, routing, networking, gRPC, app folders and test helpers.
</p>

## Install

```yaml
dependencies:
  lucia_prime: ^0.8.0
```

```dart
import 'package:lucia_prime/lucia_prime.dart';
```

That one import gives you everything in:

| Package | What it does |
|---|---|
| [lucia](https://pub.dev/packages/lucia) | Stores, cells, derived values, async states, undo, persistence |
| [flutter_lucia](https://pub.dev/packages/flutter_lucia) | `Watch`, `Scope`, forms, log viewer, DevTools panel |
| [lucia_router](https://pub.dev/packages/lucia_router) | Routing: typed screens, tabs, guards, deep links, web address sync |
| [lucia_net](https://pub.dev/packages/lucia_net) | HTTP client: retries, cancel, timeouts, cache, JSON |
| [lucia_grpc](https://pub.dev/packages/lucia_grpc) | gRPC client with its own HTTP/2 |
| [lucia_paths](https://pub.dev/packages/lucia_paths) | The app's data and cache folders on every system |

Three more imports, when you need them:

```dart
import 'package:lucia_prime/io.dart';          // dart:io transports for lucia_net and lucia_grpc
import 'package:lucia_prime/testing.dart';     // test helpers (lucia_test) and lucia_net's FakeTransport, in test files
import 'package:lucia_prime/annotations.dart' as lucia; // Lucia's `protected`, used as `@lucia.protected`
```

`annotations.dart` is kept out of the main import so that import never
clashes with Flutter's `protected`. Import it with a prefix (as above) in
any file that also imports Flutter.

## One package or several

`lucia_prime` holds no code of its own: it re-exports the packages above,
which stay on pub.dev as separate packages. Pick either:

- **`lucia_prime`**: one line, everything available.
- **The separate packages**: add only what you use, for example
  `flutter_lucia` alone.

Release builds keep only the code your app uses, so `lucia_prime` adds
nothing to app size for the parts you do not touch.

The lint rules are a separate dev dependency:
[lucia_lint](https://pub.dev/packages/lucia_lint).

## License

MIT
