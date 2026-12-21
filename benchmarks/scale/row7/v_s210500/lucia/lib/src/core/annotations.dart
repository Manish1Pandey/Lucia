/// Lucia's own annotations, so the core needs no package outside the Dart
/// SDK (zero dependencies).
library;

/// Marks a store member that only the store itself (and its subclasses)
/// may use, such as `Store.set`, `Store.update` and the concurrency tasks.
///
/// Lucia's replacement for `package:meta`'s `@protected`. The Dart analyzer
/// knows nothing about it; `lucia_lint`'s `lucia_protected_member` rule
/// reports every use outside the declaring class or its subclasses, with
/// the same rules the analyzer applies to `package:meta`'s `@protected`.
/// `lucia_lint` matches it by element (the top-level constant `protected`
/// declared in a library of package `lucia`), so a same-named annotation
/// from another package never counts.
///
/// Exported from `package:lucia/annotations.dart` only, not from
/// `package:lucia/lucia.dart`: `package:flutter/foundation.dart` exports
/// `package:meta`'s `protected`, and two imported `protected` names would
/// make every `@protected` in a Flutter app that imports both ambiguous.
const protected = _Protected();

class _Protected {
  const _Protected();
}
