import '../core.dart' show Lucia, Readable;

/// Texts per language, looked up by key, with `{placeholders}`, plural
/// forms and a fallback language. The language is a plain tag such as
/// `'en'` or `'pt_BR'` (`-` and `_` both work) read from [Lucia.locale]
/// unless a [locale] is given, so a `Watch` that calls the translations
/// rebuilds when the language changes.
///
/// ```dart
/// final t = Translations({
///   'en': {'hello': 'Hello {name}', 'items.one': '{n} item', 'items.other': '{n} items'},
///   'hi': {'hello': 'नमस्ते {name}'},
/// });
///
/// Watch((_) => Text(t('hello', {'name': 'Asha'})));
/// Lucia.locale.value = 'hi'; // every Watch using t rebuilds
/// t.plural('items', 3);      // '3 items'
/// ```
///
/// Lookup order for the language `pt_BR`: `pt_BR`, then `pt`, then the
/// [fallback] language (and its base language). A key found nowhere is
/// returned as is, so a missing text is visible but never crashes.
///
/// This works next to Flutter's `gen-l10n`: use that for the texts it
/// generates and this for the rest, or feed `Lucia.locale` to
/// `MaterialApp.locale` (see `String.toLocale` in `package:flutter_lucia`).
final class Translations {
  /// Creates translations from [texts] (language tag to key to text).
  /// [fallback] is the language used for keys the current language lacks.
  /// [locale] is the language to follow; the default is [Lucia.locale].
  Translations(
    Map<String, Map<String, String>> texts, {
    this.fallback = 'en',
    Readable<String>? locale,
  }) : _locale = locale ?? Lucia.locale,
       _texts = {
         for (final e in texts.entries) _tag(e.key): Map.unmodifiable(e.value),
       };

  /// The language used when the current language has no text for a key.
  final String fallback;

  final Readable<String> _locale;
  final Map<String, Map<String, String>> _texts;

  static String _tag(String tag) => tag.trim().replaceAll('-', '_');

  /// The language tags this object has texts for.
  Iterable<String> get locales => _texts.keys;

  /// The text for [key] in the current language with each `{name}` replaced
  /// by `args['name']`. Reading the current language subscribes a `Watch`.
  /// A placeholder without a value stays as written.
  String call(String key, [Map<String, Object?> args = const {}]) {
    final text = _find(key) ?? key;
    if (args.isEmpty || !text.contains('{')) return text;
    return text.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
      final name = m[1]!;
      return args.containsKey(name) ? '${args[name]}' : m[0]!;
    });
  }

  /// The plural form of [key] for [count]: `key.zero` when [count] is 0
  /// and that key exists, `key.one` for 1, otherwise `key.other`; falls back
  /// to `key.other`, then to [key]. `{n}` is replaced by [count], and
  /// [args] fills other placeholders.
  String plural(String key, num count, [Map<String, Object?> args = const {}]) {
    final form = count == 0 && _find('$key.zero') != null
        ? 'zero'
        : count == 1
        ? 'one'
        : 'other';
    final picked = _find('$key.$form') != null ? '$key.$form' : '$key.other';
    final name = _find(picked) != null ? picked : key;
    return call(name, {'n': count, ...args});
  }

  /// Whether the current language, its base language or the fallback has
  /// a text for [key].
  bool has(String key) => _find(key) != null;

  String? _find(String key) {
    for (final tag in _chain(_tag(_locale.state))) {
      final text = _texts[tag]?[key];
      if (text != null) return text;
    }
    return null;
  }

  Iterable<String> _chain(String tag) sync* {
    yield tag;
    final cut = tag.indexOf('_');
    if (cut > 0) yield tag.substring(0, cut);
    final fb = _tag(fallback);
    if (fb != tag) {
      yield fb;
      final fcut = fb.indexOf('_');
      if (fcut > 0) yield fb.substring(0, fcut);
    }
  }
}
