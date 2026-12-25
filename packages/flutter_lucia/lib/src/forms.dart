import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:lucia/lucia.dart';

import 'child_stores.dart';
import 'text_cell.dart';

/// Ready-made checks for `TextCell(validate: ...)`. Each returns a function
/// from the text to an error message, or null when the text is fine. Pass
/// your own message as the last argument.
///
/// ```dart
/// TextCell(validate: Validators.all([
///   Validators.required(),
///   Validators.minLength(8),
/// ]));
/// ```
abstract final class Validators {
  /// The text must not be empty or only spaces.
  static String? Function(String) required([String message = 'Required']) =>
      (text) => text.trim().isEmpty ? message : null;

  /// Runs [check] only when the text is not empty, so an empty optional
  /// field passes: `Validators.optional(Validators.email())`.
  static String? Function(String) optional(String? Function(String) check) =>
      (text) => text.isEmpty ? null : check(text);

  /// The text must look like an e-mail address (`name@host.tld`). Empty
  /// text fails too; wrap in [optional] to allow it.
  static String? Function(String) email([String message = 'Invalid email']) =>
      (text) => _email.hasMatch(text.trim()) ? null : message;

  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  /// The text must have at least [length] characters (so empty fails).
  static String? Function(String) minLength(int length, [String? message]) =>
      (text) => text.length >= length
      ? null
      : message ?? 'At least $length characters';

  /// The text must have at most [length] characters.
  static String? Function(String) maxLength(int length, [String? message]) =>
      (text) => text.length <= length
      ? null
      : message ?? 'At most $length characters';

  /// The text must match [pattern] (so empty fails unless the pattern
  /// accepts it).
  static String? Function(String) pattern(
    RegExp pattern, [
    String message = 'Invalid format',
  ]) =>
      (text) => pattern.hasMatch(text) ? null : message;

  /// The text must equal the text of [other] (a "confirm password" field).
  /// Reading it inside `FormCells.isValid` subscribes to [other] too.
  static String? Function(String) sameAs(
    TextCell other, [
    String message = 'Does not match',
  ]) =>
      (text) => text == other.state ? null : message;

  /// Runs [checks] in order and returns the first error.
  static String? Function(String) all(List<String? Function(String)> checks) =>
      (text) {
        for (final check in checks) {
          final message = check(text);
          if (message != null) return message;
        }
        return null;
      };
}

/// A group of [TextCell]s that are valid, submitted and reset together.
///
/// ```dart
/// class LoginStore extends Store<void> {
///   LoginStore() : super(null);
///   late final email = own(TextCell(validate: Validators.email()));
///   late final password = own(TextCell(validate: Validators.minLength(8)));
///   late final form = own(FormCells([email, password]));
///
///   Future<void> login() => form.submit(() => api.login(email.value, password.value));
/// }
/// ```
///
/// The group does not own its fields: dispose them where you made them.
final class FormCells implements Disposable {
  /// Creates a group of [fields]. Their current texts are what [reset]
  /// returns to.
  FormCells(List<TextCell> fields)
    : fields = List.unmodifiable(fields),
      _initial = [for (final f in fields) f.peek] {
    noteChildStoreOwner(this);
    isValid = Derived<bool>(
      () => fields.fold(true, (all, f) => f.isValid.state && all),
    );
    errors = Derived<List<String>>(
      () => [
        for (final f in fields)
          if (f.error.state case final message?) message,
      ],
    );
  }

  /// The fields of the group, in the order given.
  final List<TextCell> fields;
  final List<String> _initial;
  final Cell<bool> _submitting = Cell(false, label: 'FormCells.submitting');

  /// Whether every field passes its `validate` right now (also before any
  /// error is shown). Use it to enable a button.
  late final Derived<bool> isValid;

  /// The error messages currently shown, in field order.
  late final Derived<List<String>> errors;

  /// True while the function given to [submit] runs, so a button can show
  /// a spinner and ignore taps.
  Readable<bool> get isSubmitting => _submitting;

  /// Checks every field (all errors show at once) and returns whether all
  /// passed. The first bad field takes the focus: the `TextField` or
  /// `EditableText` showing its `controller` (no need to pass
  /// `focusNode: cell.focusNode`), or else the cell's own `focusNode` when
  /// a widget uses it.
  bool validate() {
    TextCell? first;
    for (final f in fields) {
      if (!f.validateNow()) first ??= f;
    }
    if (first != null) _focus(first);
    return first == null;
  }

  static void _focus(TextCell field) {
    final FocusManager manager;
    try {
      manager = WidgetsBinding.instance.focusManager;
    } catch (_) {
      // No binding (a plain unit test or pure-Dart store logic): there is
      // no widget tree to search, so just ask the cell's own node. Debug
      // builds throw a FlutterError here; release and profile builds throw
      // a TypeError (null check), so catch both.
      field.focusNode.requestFocus();
      return;
    }
    final controller = field.controller;
    // A TextField makes its own focus node and hands it to the
    // EditableText it builds: find the one showing this cell's controller.
    for (final node in manager.rootScope.descendants) {
      final context = node.context;
      if (context == null || !context.mounted) continue;
      final editable = context.findAncestorWidgetOfExactType<EditableText>();
      if (editable != null &&
          identical(editable.focusNode, node) &&
          identical(editable.controller, controller)) {
        node.requestFocus();
        return;
      }
    }
    // A widget wired to the cell's own node (a custom field).
    final own = field.focusNode;
    if (own.context != null) own.requestFocus();
  }

  /// Validates every field; when all pass, runs [onValid] and returns true.
  /// Returns false, without running [onValid], when a field is bad, or when
  /// a previous submit is still running. An error thrown by [onValid] is
  /// rethrown after [isSubmitting] is reset.
  Future<bool> submit(FutureOr<void> Function() onValid) async {
    if (_submitting.peek || !validate()) return false;
    _submitting.set(true);
    try {
      await onValid();
      return true;
    } finally {
      if (!_submitting.isDisposed) _submitting.set(false);
    }
  }

  /// Puts every field back to the text it had when the group was made (or
  /// at the last [markSaved]) and hides all errors.
  void reset() {
    for (var i = 0; i < fields.length; i++) {
      fields[i]
        ..set(_initial[i])
        ..clearError();
    }
  }

  Cell<int>? _savedAt;
  Derived<bool>? _dirty;

  /// Whether any field's text differs from the text it had when the group
  /// was made or at the last [markSaved]: ask "discard changes?" before
  /// leaving, or enable a Save button. Made on first use.
  Derived<bool> get isDirty {
    final saved = _savedAt ??= markChildStore(Cell<int>(0), this);
    return _dirty ??= markChildStore(
      Derived<bool>(() {
        saved.state; // recompute after markSaved
        for (var i = 0; i < fields.length; i++) {
          if (fields[i].state != _initial[i]) return true;
        }
        return false;
      }),
      this,
    );
  }

  /// Takes the current texts as the saved ones: [isDirty] turns false and
  /// [reset] returns to them. Call it after a successful save.
  void markSaved() {
    for (var i = 0; i < fields.length; i++) {
      _initial[i] = fields[i].peek;
    }
    final saved = _savedAt;
    if (saved != null) saved.set(saved.peek + 1);
  }

  @override
  void dispose() {
    isValid.dispose();
    errors.dispose();
    _submitting.dispose();
    _dirty?.dispose();
    _savedAt?.dispose();
  }
}

/// Language tags as Flutter [Locale]s, so `Lucia.locale` can drive
/// `MaterialApp.locale` and `gen-l10n` next to `Translations`.
extension LuciaLocaleTag on String {
  /// This tag (`'en'`, `'pt_BR'`, `'zh-Hant-TW'`) as a [Locale].
  ///
  /// ```dart
  /// Watch((_) => MaterialApp(locale: Lucia.locale.state.toLocale(), ...))
  /// ```
  Locale toLocale() {
    final parts = replaceAll('-', '_').split('_');
    String? script;
    String? country;
    for (final part in parts.skip(1)) {
      if (part.length == 4) {
        script = part;
      } else {
        country = part;
      }
    }
    return Locale.fromSubtags(
      languageCode: parts.first,
      scriptCode: script,
      countryCode: country,
    );
  }
}
