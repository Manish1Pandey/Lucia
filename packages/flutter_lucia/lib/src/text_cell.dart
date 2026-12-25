import 'package:flutter/widgets.dart';
import 'package:lucia/annotations.dart' as lucia;
import 'package:lucia/lucia.dart';

import 'child_stores.dart';

/// When a [TextCell] with `validate` checks its text.
enum ValidateOn {
  /// After every change of the text (default).
  change,

  /// Only when [TextCell.validateNow] (or a form's `submit`) runs; after a
  /// failed check the error follows every change until it is fixed.
  submit,
}

/// The text of one text field as a store, with the
/// [TextEditingController] and [FocusNode] the field needs, so a store can
/// own its input and the screen can stay a `StatelessWidget`.
///
/// ```dart
/// class TodoStore extends Store<List<String>> {
///   TodoStore() : super(const []);
///   late final input = own(TextCell());
///
///   void submit() {
///     set([...state, input.value]);
///     input.clear();
///   }
/// }
///
/// TextField(controller: todos.input.controller,
///     onSubmitted: (_) => todos.submit())
/// ```
///
/// The state is the field's text and works like a `Cell<String>`:
/// reading [value] or `state` inside a `Watch` subscribes; [set], [clear]
/// and `value =` change it, and the field shows the new text. Typing
/// changes it as the action `edit`. Selection or composing changes alone
/// are not state changes.
///
/// [controller] and [focusNode] are made on first use and disposed with
/// the cell; own the cell in its store (`textCell()`, or
/// `own(TextCell())`) or create it in a `Scope`, and it ends with the
/// screen. Use one cell per text field.
///
/// Pass `validate` to check the text: it returns the error message, or
/// null when the text is fine. [error] then holds the message (null when
/// fine) and [isValid] tells whether the text passes right now.
///
/// ```dart
/// final email = TextCell(validate: Validators.email());
/// Watch((_) => Text(email.error.state ?? ''));
/// ```
///
/// Without `validate` nothing is created or listened to: the feature costs
/// nothing. Group several fields with `FormCells`.
final class TextCell extends Store<String> {
  /// Creates a cell holding [text]; [label] names it in DevTools.
  ///
  /// [validate] returns an error message for a bad text and null for a good
  /// one; [validateOn] chooses when it runs (see [ValidateOn]).
  TextCell({
    String text = '',
    super.label,
    String? Function(String text)? validate,
    ValidateOn validateOn = ValidateOn.change,
  }) : _validate = validate,
       _validateOn = validateOn,
       super(text) {
    noteChildStoreOwner(this);
    if (validate != null) addListener(_revalidate);
  }

  final String? Function(String text)? _validate;
  final ValidateOn _validateOn;
  Cell<String?>? _errorCell;
  Derived<bool>? _validCell;

  /// The current error message, null when the text is fine or not checked
  /// yet. Reading `error.state` inside a `Watch` subscribes.
  Readable<String?> get error =>
      _errorCell ??= markChildStore(Cell<String?>(null), this);

  /// Whether the text passes `validate` right now, whether or not an error
  /// is shown yet; always true without `validate`. Use it to enable a
  /// submit button.
  Derived<bool> get isValid => _validCell ??= markChildStore(
    Derived<bool>(() => _validate == null || _validate(state) == null),
    this,
  );

  /// Checks the text now, shows the error and returns whether it passed.
  bool validateNow() {
    final check = _validate;
    if (check == null) return true;
    final message = check(peek);
    _setError(message);
    return message == null;
  }

  /// Removes the shown error without changing the text.
  void clearError() => _setError(null);

  /// Shows [message] as this field's error although `validate` passed:
  /// an error from the server ("email already taken"). It stays until the
  /// text changes (then `validate`, if any, decides again) or
  /// [clearError] runs. Does not change [isValid].
  ///
  /// ```dart
  /// on EmailTaken { email.showError('This email is already used'); }
  /// ```
  void showError(String message) {
    _setError(message);
    if (_validate != null || _clearOnEdit) return;
    _clearOnEdit = true;
    void edited() {
      removeListener(edited);
      _clearOnEdit = false;
      clearError();
    }

    addListener(edited);
  }

  bool _clearOnEdit = false;

  void _setError(String? message) {
    final cell = _errorCell ??= markChildStore(Cell<String?>(null), this);
    if (cell.peek == message || cell.isDisposed) return;
    Lucia.action('validate', () => cell.set(message));
  }

  void _revalidate() {
    if (_validateOn == ValidateOn.change || _errorCell?.peek != null) {
      validateNow();
    }
  }

  TextEditingController? _controller;
  FocusNode? _focusNode;

  /// The controller to pass to `TextField` or `EditableText`, made on
  /// first use with the current text. Do not dispose it yourself: the cell
  /// does that in [dispose].
  TextEditingController get controller {
    final existing = _controller;
    if (existing != null) return existing;
    final made = TextEditingController(text: peek);
    _controller = made;
    made.addListener(_fromField);
    // Changes made through the store in any way (set, update, test
    // helpers, time travel) reach the field through this listener.
    addListener(_toField);
    return made;
  }

  /// A focus node for the field, made on first use and disposed with the
  /// cell. `EditableText` needs one; `TextField` makes its own.
  FocusNode get focusNode => _focusNode ??= FocusNode(debugLabel: 'TextCell');

  /// The text: reading subscribes like `state`, writing is [set].
  String get value => state;
  set value(String text) => set(text);

  /// Replaces the text; the field shows it with the cursor at the end.
  /// Public, unlike `Store.set`.
  @override
  void set(String value) => super.set(value);

  /// Replaces the text with `change(text)`. Public, unlike `Store.update`.
  @override
  void update(String Function(String state) change) => super.update(change);

  /// Empties the field.
  void clear() => set('');

  void _fromField() {
    final text = _controller!.text;
    if (text == peek || isDisposed) return;
    Lucia.action('edit', () => super.set(text));
  }

  void _toField() {
    final field = _controller;
    final text = peek;
    if (field == null || field.text == text) return;
    field.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  void dispose() {
    if (isDisposed) return;
    final field = _controller;
    if (field != null) {
      removeListener(_toField);
      field.removeListener(_fromField);
    }
    super.dispose();
    _errorCell?.dispose();
    _validCell?.dispose();
    field?.dispose();
    _focusNode?.dispose();
    _controller = null;
    _focusNode = null;
  }

  /// The text, so `Text('$input')` inside a `Watch` stays current.
  @override
  String toString() => state;
}

/// A [TextCell] field of a store, made and disposed with it in one step:
/// inside a store, `late final input = textCell();` is the same as
/// `late final input = own(TextCell());`.
///
/// ```dart
/// class TodoStore extends Store<List<String>> {
///   TodoStore() : super(const []);
///   late final input = textCell();
/// }
/// ```
extension StoreTextFields<S extends Store<Object?>> on S {
  /// A [TextCell] holding [text], disposed with this store. The arguments
  /// are those of [TextCell.new].
  @lucia.protected
  TextCell textCell({
    String text = '',
    String? label,
    String? Function(String text)? validate,
    ValidateOn validateOn = ValidateOn.change,
  }) => own(
    TextCell(
      text: text,
      label: label,
      validate: validate,
      validateOn: validateOn,
    ),
  );
}
