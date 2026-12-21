/// Lucia's own annotations (zero dependencies: no `package:meta`).
///
/// [protected] marks store members only the store itself may use;
/// `lucia_lint`'s `lucia_protected_member` rule enforces it in the IDE and
/// in `dart analyze`. Not exported from `package:lucia/lucia.dart`, so it
/// never clashes with the `protected` that `package:flutter/foundation.dart`
/// exports from `package:meta`; import this library (with a prefix if the
/// file also imports Flutter) to mark your own store members.
library;

export 'src/core/annotations.dart' show protected;
