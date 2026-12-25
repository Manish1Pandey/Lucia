import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class _Boom implements Disposable {
  @override
  void dispose() => throw StateError('boom');
}

class _Counted implements Disposable {
  int disposed = 0;
  @override
  void dispose() => disposed++;
}

class _Owner extends StatefulWidget {
  const _Owner(this.onState);
  final void Function(_OwnerState) onState;
  @override
  State<_Owner> createState() => _OwnerState();
}

/// Sits under CellsState, so its dispose runs only through
/// CellsState's `super.dispose()`.
mixin _SuperDisposed<W extends StatefulWidget> on State<W> {
  bool superDisposed = false;
  @override
  void dispose() {
    superDisposed = true;
    super.dispose();
  }
}

class _OwnerState extends State<_Owner> with _SuperDisposed, CellsState {
  late final Cell<int> first = cell(0);
  late final _Boom boom = own(_Boom());
  late final _Counted last = own(_Counted());
  late final _Boom boom2 = own(_Boom());

  @override
  void initState() {
    super.initState();
    first;
    boom;
    last;
    boom2;
    widget.onState(this);
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

/// Like Material's TextField: makes its own FocusNode unless given one.
class _Field extends StatefulWidget {
  const _Field({required this.controller, this.focusNode});
  final TextEditingController controller;
  final FocusNode? focusNode;
  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  final FocusNode _own = FocusNode();

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EditableText(
        controller: widget.controller,
        focusNode: widget.focusNode ?? _own,
        style: const TextStyle(),
        cursorColor: const Color(0xFF000000),
        backgroundCursorColor: const Color(0xFF000000),
      );
}

void main() {
  testWidgets('CellsState disposes every owned object when one throws, '
      'runs super.dispose and rethrows the first error', (t) async {
    late _OwnerState state;
    await t.pumpWidget(_Owner((s) => state = s));
    await t.pumpWidget(const SizedBox());
    final error = t.takeException();
    expect(error, isA<StateError>());
    expect(state.first.isDisposed, isTrue);
    expect(state.last.disposed, 1);
    expect(state.superDisposed, isTrue);
  });

  Future<(TextCell, TextCell, FormCells)> pumpForm(
    WidgetTester t, {
    required bool wire,
  }) async {
    final email = TextCell(validate: Validators.email());
    final pass = TextCell(validate: Validators.minLength(8));
    final form = FormCells([email, pass]);
    addTearDown(() {
      form.dispose();
      email.dispose();
      pass.dispose();
    });
    await t.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Column(children: [
          _Field(
            controller: email.controller,
            focusNode: wire ? email.focusNode : null,
          ),
          _Field(
            controller: pass.controller,
            focusNode: wire ? pass.focusNode : null,
          ),
        ]),
      ),
    ));
    return (email, pass, form);
  }

  for (final wire in [false, true]) {
    testWidgets('FormCells.validate focuses the first bad field '
        '(focusNode wired: $wire)', (t) async {
      final (email, _, form) = await pumpForm(t, wire: wire);
      expect(form.validate(), isFalse);
      await t.pump();
      final editables = t.widgetList<EditableText>(find.byType(EditableText));
      expect(editables.first.focusNode.hasFocus, isTrue);
      expect(editables.last.focusNode.hasFocus, isFalse);

      // Fix the first field: now the second one is the first bad field.
      email.set('a@b.co');
      expect(form.validate(), isFalse);
      await t.pump();
      expect(editables.first.focusNode.hasFocus, isFalse);
      expect(editables.last.focusNode.hasFocus, isTrue);
    });
  }
}
