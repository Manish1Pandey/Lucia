import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:lucia/src/core.dart';

import 'debug_checks.dart';
import 'watch.dart' show reassembleLucia;

/// Shows the string [text] returns, like a [Text], and follows the stores
/// it reads: a change puts the new string straight into the text's render
/// object (new layout and paint), without rebuilding any widget. An opt-in
/// fast path for a counter, a total or a status line that changes often.
///
/// ```dart
/// WatchText(() => '${count.state}')
/// WatchText(() => '${cart.length} items', style: const TextStyle(fontSize: 20))
/// ```
///
/// It is a [Text] in every other way: the same parameters,
/// [DefaultTextStyle], bold text and text scaling from [MediaQuery],
/// [SelectionArea], and semantics (the shown string is the label unless
/// [semanticsLabel] is given). Reads of `.state` / `.select` in [text] are
/// tracked; reads through `context` are not, so take the store from the
/// context in the enclosing build and read it in [text].
///
/// A parent rebuild, a hot reload or a change of an inherited text setting
/// builds it again as usual. Use `Watch` when the widget itself, not only
/// its string, depends on a store.
class WatchText extends StatefulWidget {
  /// Shows [text]'s string; the other parameters are those of [Text].
  const WatchText(
    this.text, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  });

  /// Returns the string to show. Store reads here are tracked.
  final String Function() text;

  /// See [Text.style].
  final TextStyle? style;

  /// See [Text.strutStyle].
  final StrutStyle? strutStyle;

  /// See [Text.textAlign].
  final TextAlign? textAlign;

  /// See [Text.textDirection].
  final TextDirection? textDirection;

  /// See [Text.locale].
  final Locale? locale;

  /// See [Text.softWrap].
  final bool? softWrap;

  /// See [Text.overflow].
  final TextOverflow? overflow;

  /// See [Text.textScaler].
  final TextScaler? textScaler;

  /// See [Text.maxLines].
  final int? maxLines;

  /// See [Text.semanticsLabel]. A fixed label; leave it null for the label
  /// to follow the shown string.
  final String? semanticsLabel;

  /// See [Text.textWidthBasis].
  final TextWidthBasis? textWidthBasis;

  /// See [Text.textHeightBehavior].
  final TextHeightBehavior? textHeightBehavior;

  /// See [Text.selectionColor].
  final Color? selectionColor;

  @override
  State<WatchText> createState() => _WatchTextState();
}

class _WatchTextState extends State<WatchText> {
  late final Tracker _tracker = Tracker(_onStale);
  String _value = '';
  RenderParagraph? _paragraph;
  bool _deferred = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    assert(debugInstallLuciaChecks());
  }

  void _onStale() {
    if (!mounted) return;
    final binding = SchedulerBinding.instance;
    // During build or layout a render object must not change: do it after
    // the frame (and ask for one).
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      if (_deferred) return;
      _deferred = true;
      binding.addPostFrameCallback((_) {
        _deferred = false;
        if (mounted) _refresh();
      });
      binding.ensureVisualUpdate();
      return;
    }
    _refresh();
  }

  void _refresh() {
    final next = _tracker.track(widget.text);
    if (next == _value) return;
    _value = next;
    final element = context as Element;
    if (element.dirty) return; // a build is coming and will show it
    var paragraph = _paragraph;
    if (paragraph == null || !paragraph.attached) {
      paragraph = _paragraph = _find(element);
    }
    final old = paragraph?.text;
    // Only a plain span made by Text from the string is patched; anything
    // else (spacing overrides from MediaQuery, for example) rebuilds the
    // inner Text, which reads the current string.
    if (paragraph != null &&
        old is TextSpan &&
        old.runtimeType == TextSpan &&
        old.children == null &&
        old.recognizer == null) {
      paragraph.text = TextSpan(
        text: next,
        style: old.style,
        locale: old.locale,
        spellOut: old.spellOut,
        semanticsLabel: old.semanticsLabel,
        semanticsIdentifier: old.semanticsIdentifier,
        mouseCursor: old.mouseCursor,
        onEnter: old.onEnter,
        onExit: old.onExit,
      );
    } else {
      element.visitChildElements((child) => child.markNeedsBuild());
    }
  }

  static RenderParagraph? _find(Element element) {
    RenderParagraph? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is RenderObjectElement && e.renderObject is RenderParagraph) {
        found = e.renderObject as RenderParagraph;
        return;
      }
      e.visitChildElements(visit);
    }

    element.visitChildElements(visit);
    return found;
  }

  @override
  void reassemble() {
    super.reassemble();
    reassembleLucia();
  }

  @override
  Widget build(BuildContext context) {
    // The inner RichText reads these when no textDirection / locale is
    // given; depending on them here builds this widget (and so the RichText
    // with the current string) first when they change.
    if (widget.textDirection == null) Directionality.maybeOf(context);
    if (widget.locale == null) Localizations.maybeLocaleOf(context);
    _value = _tracker.track(widget.text);
    return _LiveText(this);
  }

  @override
  void dispose() {
    _tracker.unsubscribe();
    _paragraph = null;
    super.dispose();
  }
}

/// A [Text] whose string is read from the state at build time, so a
/// rebuild of this element alone (an inherited text setting changed) shows
/// the current string, not the one from the last full build.
class _LiveText extends Text {
  _LiveText(this._state)
    : super(
        '',
        style: _state.widget.style,
        strutStyle: _state.widget.strutStyle,
        textAlign: _state.widget.textAlign,
        textDirection: _state.widget.textDirection,
        locale: _state.widget.locale,
        softWrap: _state.widget.softWrap,
        overflow: _state.widget.overflow,
        textScaler: _state.widget.textScaler,
        maxLines: _state.widget.maxLines,
        semanticsLabel: _state.widget.semanticsLabel,
        textWidthBasis: _state.widget.textWidthBasis,
        textHeightBehavior: _state.widget.textHeightBehavior,
        selectionColor: _state.widget.selectionColor,
      );

  final _WatchTextState _state;

  @override
  String get data => _state._value;
}
