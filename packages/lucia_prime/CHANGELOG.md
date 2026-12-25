<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/lucia-mask-tricolor-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

## Unreleased

- The README imports `annotations.dart` with a prefix (`as lucia`, used as
  `@lucia.protected`); without one, `@protected` is ambiguous in files that
  also import Flutter.
- The minimum Flutter version is now 3.47.0, the same as lucia_router needs.
- `package:lucia_prime/testing.dart` also exports `lucia_net`'s test
  transport (`FakeTransport`, `FakeRequest`), and the new
  `package:lucia_prime/annotations.dart` exports Lucia's `protected`.
- The README lists all three extra imports (`io.dart`, `testing.dart`,
  `annotations.dart`).

## 0.8.0

First release: re-exports `flutter_lucia` (with `lucia`), `lucia_router`,
`lucia_net`, `lucia_grpc` and `lucia_paths` from
`package:lucia_prime/lucia_prime.dart`; their dart:io parts from
`package:lucia_prime/io.dart`; `lucia_test` from
`package:lucia_prime/testing.dart`.
