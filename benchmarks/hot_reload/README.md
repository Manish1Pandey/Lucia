<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Hot reload of inline formulas (scorecard row 19)

A Flutter app with inline `Derived(() => ...)` formulas, and a driver that
edits them, hot reloads through `flutter run --machine` and checks that the
new formulas show with the state kept.

```sh
python3 tool/drive.py macos        # or an iOS Simulator id
```

The result goes to `results/<device>.json`; `lib/main.dart` is restored at
the end. The same check on the plain Dart VM runs in
`packages/lucia/test/hot_inline_reload_test.dart`.
