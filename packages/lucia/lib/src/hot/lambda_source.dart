// Finds a function literal in Dart source text, for hot reload of inline
// `Derived(() => ...)` formulas (debug builds only). Pure string work: no
// analyzer, so it only has to recognise where a literal starts and ends.

/// The source of the function literal that starts at [start] (its `(`):
/// `(params) => expression` or `(params) { body }`. Null when [start] is
/// not the start of one.
String? lambdaAt(String src, int start) {
  if (start < 0 || start >= src.length || src.codeUnitAt(start) != _lp) {
    return null;
  }
  final params = _skipGroup(src, start);
  if (params < 0) return null;
  final i = _skipBlank(src, params);
  if (i + 1 < src.length &&
      src.codeUnitAt(i) == _eq &&
      src.codeUnitAt(i + 1) == _gt) {
    final end = _expressionEnd(src, i + 2);
    if (end < 0) return null;
    final text = src.substring(start, end).trimRight();
    return text.length > i + 2 - start ? text : null;
  }
  if (i < src.length && src.codeUnitAt(i) == _lb) {
    final end = _skipGroup(src, i);
    if (end < 0) return null;
    return src.substring(start, end);
  }
  return null;
}

/// Where a literal sits in a file, found again after the file is edited:
/// the code before it on its line (or the line above, when it starts a
/// line), and which match of that text it is.
final class LambdaSite {
  LambdaSite._(this.anchor, this.ownLine, this.index, this.count);

  /// The site of the literal at [start] in [src].
  factory LambdaSite.of(String src, int start) {
    final lineStart = _lineStart(src, start);
    final before = src.substring(lineStart, start).trimLeft();
    if (before.isNotEmpty) {
      final hits = _sameLineHits(src, before);
      return LambdaSite._(before, false, hits.indexOf(start), hits.length);
    }
    final prev = _previousLine(src, lineStart);
    final hits = _nextLineHits(src, prev);
    return LambdaSite._(prev, true, hits.indexOf(start), hits.length);
  }

  /// The code before the literal on its line, or the line above it.
  final String anchor;

  /// Whether the literal starts its own line ([anchor] is the line above).
  final bool ownLine;

  /// Which match of [anchor] the literal follows, from the top; -1 if none.
  final int index;

  /// How many matches of [anchor] the file had.
  final int count;

  /// Where the literal starts in [src], an edited copy of the file. Null
  /// when the code around it changed so that it cannot be told apart.
  int? find(String src) {
    if (index < 0 || anchor.isEmpty) return null;
    final hits = ownLine
        ? _nextLineHits(src, anchor)
        : _sameLineHits(src, anchor);
    if (hits.length != count) return null;
    return hits[index];
  }
}

const _lp = 0x28, _rp = 0x29, _lb = 0x7B, _rb = 0x7D, _ls = 0x5B, _rs = 0x5D;
const _eq = 0x3D, _gt = 0x3E, _comma = 0x2C, _semi = 0x3B, _slash = 0x2F;
const _star = 0x2A, _nl = 0x0A, _sq = 0x27, _dq = 0x22, _r = 0x72;
const _dollar = 0x24, _bs = 0x5C, _lt = 0x3C, _dot = 0x2E, _qm = 0x3F;
const _bang = 0x21;

int _lineStart(String src, int i) {
  var s = i;
  while (s > 0 && src.codeUnitAt(s - 1) != _nl) {
    s--;
  }
  return s;
}

int _lineEnd(String src, int i) {
  final e = src.indexOf('\n', i);
  return e < 0 ? src.length : e;
}

String _previousLine(String src, int lineStart) {
  var end = lineStart - 1;
  while (end > 0) {
    final s = _lineStart(src, end);
    final line = src.substring(s, end).trim();
    if (line.isNotEmpty) return line;
    end = s - 1;
  }
  return '';
}

/// Offsets just past [anchor] where a line, leading blanks left out,
/// starts with it.
List<int> _sameLineHits(String src, String anchor) {
  final hits = <int>[];
  var s = 0;
  while (s <= src.length) {
    final e = _lineEnd(src, s);
    var c = s;
    while (c < e && _isBlank(src.codeUnitAt(c))) {
      c++;
    }
    if (src.startsWith(anchor, c)) hits.add(c + anchor.length);
    s = e + 1;
  }
  return hits;
}

/// First code offsets of the lines that follow a line equal to [anchor]
/// (blanks trimmed), blank lines skipped.
List<int> _nextLineHits(String src, String anchor) {
  final hits = <int>[];
  var s = 0;
  while (s < src.length) {
    final e = _lineEnd(src, s);
    if (src.substring(s, e).trim() == anchor) {
      var c = e + 1;
      while (c < src.length && _isBlank(src.codeUnitAt(c))) {
        c++;
      }
      if (c < src.length) hits.add(c);
    }
    s = e + 1;
  }
  return hits;
}

bool _isBlank(int c) => c == 0x20 || c == 0x09 || c == _nl || c == 0x0D;

/// Past blanks and comments.
int _skipBlank(String src, int i) {
  while (i < src.length) {
    final c = src.codeUnitAt(i);
    if (_isBlank(c)) {
      i++;
    } else if (c == _slash && i + 1 < src.length) {
      final n = src.codeUnitAt(i + 1);
      if (n == _slash) {
        i = _lineEnd(src, i);
      } else if (n == _star) {
        i = _skipBlockComment(src, i);
        if (i < 0) return src.length;
      } else {
        return i;
      }
    } else {
      return i;
    }
  }
  return i;
}

int _skipBlockComment(String src, int i) {
  var depth = 0;
  while (i + 1 < src.length) {
    final a = src.codeUnitAt(i), b = src.codeUnitAt(i + 1);
    if (a == _slash && b == _star) {
      depth++;
      i += 2;
    } else if (a == _star && b == _slash) {
      depth--;
      i += 2;
      if (depth == 0) return i;
    } else {
      i++;
    }
  }
  return -1;
}

/// Past the bracket group that opens at [i] (`(`, `[` or `{`); -1 when it
/// does not close.
int _skipGroup(String src, int i) {
  final close = switch (src.codeUnitAt(i)) {
    _lp => _rp,
    _ls => _rs,
    _ => _rb,
  };
  i++;
  while (true) {
    i = _skipBlank(src, i);
    if (i >= src.length) return -1;
    final c = src.codeUnitAt(i);
    if (c == close) return i + 1;
    if (c == _lp || c == _ls || c == _lb) {
      i = _skipGroup(src, i);
      if (i < 0) return -1;
    } else if (c == _rp || c == _rs || c == _rb) {
      return -1;
    } else if (c == _sq || c == _dq || (c == _r && _quoteAt(src, i + 1))) {
      i = _skipString(src, i);
      if (i < 0) return -1;
    } else if (_isWordChar(c)) {
      while (i < src.length && _isWordChar(src.codeUnitAt(i))) {
        i++;
      }
    } else {
      i++;
    }
  }
}

/// The end of an arrow body: the first `,` `;` or closing bracket that is
/// not nested.
int _expressionEnd(String src, int i) {
  while (true) {
    i = _skipBlank(src, i);
    if (i >= src.length) return src.length;
    final c = src.codeUnitAt(i);
    if (c == _comma || c == _semi || c == _rp || c == _rs || c == _rb) {
      return i;
    }
    if (c == _lp || c == _ls || c == _lb) {
      i = _skipGroup(src, i);
      if (i < 0) return -1;
    } else if (c == _lt) {
      // Type arguments (`<String, int>{}`, `f<A, B>(x)`): their commas do
      // not end the body. Anything else is a comparison.
      i = _skipTypeArgs(src, i) ?? i + 1;
    } else if (c == _sq || c == _dq || (c == _r && _quoteAt(src, i + 1))) {
      i = _skipString(src, i);
      if (i < 0) return -1;
    } else if (_isWordChar(c)) {
      // A word: skip it whole, so an `r` inside it is not a raw string.
      final start = i;
      while (i < src.length && _isWordChar(src.codeUnitAt(i))) {
        i++;
      }
      // After `is` / `as` comes a type, so its type arguments may be
      // followed by anything (`as Map<String, dynamic>?`,
      // `is Map<K, V> ? a : b`).
      if (i - start == 2 &&
          (start == 0 || src.codeUnitAt(start - 1) != _dot) &&
          (src.startsWith('is', start) || src.startsWith('as', start))) {
        i = _skipTypeAfterKeyword(src, i);
      }
    } else {
      i++;
    }
  }
}

/// Past the type name (and its type arguments) that follows `is`, `is!`
/// or `as` ending at [i]; [i] itself when there is no such type.
int _skipTypeAfterKeyword(String src, int i) {
  var j = i;
  if (j < src.length && src.codeUnitAt(j) == _bang) j++;
  j = _skipBlank(src, j);
  final nameStart = j;
  while (j < src.length &&
      (_isWordChar(src.codeUnitAt(j)) || src.codeUnitAt(j) == _dot)) {
    j++;
  }
  if (j == nameStart) return i;
  final next = _skipBlank(src, j);
  if (next < src.length && src.codeUnitAt(next) == _lt) {
    return _skipTypeArgs(src, next, afterType: true) ?? j;
  }
  return j;
}

/// Past the type arguments that open with the `<` at [i], or null when
/// they are not type arguments: only names, `.`, `?`, `,` and nested
/// `<` `>` inside, and followed by `(`, `[`, `{`, `.` or the end of the
/// body (as Dart decides for `f<a, b>(c)`). With [afterType] (the `<`
/// follows a type name after `is` / `as`) anything may follow them.
/// Function types (`Function(int)`, `Function<T>(T)`) and record types
/// (`(int, String)`) inside are skipped whole.
int? _skipTypeArgs(String src, int i, {bool afterType = false}) {
  var depth = 0;
  // The previous token: a `(` may open a parameter list after `Function`
  // or a record type after `<` or `,`.
  var parenOk = false;
  while (true) {
    i = _skipBlank(src, i);
    if (i >= src.length) return null;
    final c = src.codeUnitAt(i);
    if (c == _lt) {
      depth++;
      i++;
      parenOk = true;
    } else if (c == _gt) {
      i++;
      if (--depth == 0) break;
      // A generic function type: `Function<T>(T)`.
      parenOk = true;
    } else if (_isWordChar(c)) {
      final start = i;
      while (i < src.length && _isWordChar(src.codeUnitAt(i))) {
        i++;
      }
      parenOk = i - start == 8 && src.startsWith('Function', start);
    } else if (c == _lp && parenOk) {
      i = _skipGroup(src, i);
      if (i < 0) return null;
      parenOk = false;
    } else if (c == _comma || c == _dot || c == _qm) {
      i++;
      parenOk = c == _comma;
    } else {
      return null;
    }
  }
  if (afterType) return i;
  final next = _skipBlank(src, i);
  if (next >= src.length) return i;
  final n = src.codeUnitAt(next);
  if (n == _lp ||
      n == _ls ||
      n == _lb ||
      n == _dot ||
      n == _comma ||
      n == _semi ||
      n == _rp ||
      n == _rs ||
      n == _rb) {
    return i;
  }
  return null;
}

bool _isWordChar(int c) =>
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    c == 0x5F ||
    c == _dollar;

bool _quoteAt(String src, int i) =>
    i < src.length && (src.codeUnitAt(i) == _sq || src.codeUnitAt(i) == _dq);

/// Past the string literal at [i] (raw, triple-quoted and `${}` included).
int _skipString(String src, int i) {
  var raw = false;
  if (src.codeUnitAt(i) == _r) {
    raw = true;
    i++;
  }
  final q = src.codeUnitAt(i);
  final triple =
      i + 2 < src.length &&
      src.codeUnitAt(i + 1) == q &&
      src.codeUnitAt(i + 2) == q;
  i += triple ? 3 : 1;
  while (i < src.length) {
    final c = src.codeUnitAt(i);
    if (!raw && c == _bs) {
      i += 2;
      continue;
    }
    if (!raw &&
        c == _dollar &&
        i + 1 < src.length &&
        src.codeUnitAt(i + 1) == _lb) {
      i = _skipGroup(src, i + 1);
      if (i < 0) return -1;
      continue;
    }
    if (c == q) {
      if (!triple) return i + 1;
      if (i + 2 < src.length &&
          src.codeUnitAt(i + 1) == q &&
          src.codeUnitAt(i + 2) == q) {
        return i + 3;
      }
    } else if (c == _nl && !triple) {
      return -1;
    }
    i++;
  }
  return -1;
}

/// Whether the function literal [literal] reads a name that [enclosing]
/// (the rest of the member the literal sits in, the literal left out)
/// declares as a local variable, a parameter or a local function. It errs
/// towards true: a name it cannot tell apart from a local counts as one.
bool readsEnclosingLocal(String literal, String enclosing) {
  final declared = _declaredNames(_tokens(enclosing));
  if (declared.isEmpty) return false;
  final t = _tokens(literal);
  for (var i = 0; i < t.length; i++) {
    final w = t[i];
    if (!_isName(w) || _keywords.contains(w)) continue;
    if (i > 0 && _memberAccess.contains(t[i - 1])) continue;
    if (declared.contains(w)) return true;
  }
  return false;
}

const _memberAccess = {'.', '?.', '..'};
const _declaring = {'var', 'final', 'late', 'required', 'covariant'};
const _keywords = {
  'abstract',
  'as',
  'assert',
  'async',
  'await',
  'base',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'default',
  'deferred',
  'do',
  'else',
  'enum',
  'export',
  'extends',
  'extension',
  'external',
  'factory',
  'false',
  'finally',
  'for',
  'hide',
  'if',
  'implements',
  'import',
  'in',
  'interface',
  'is',
  'library',
  'mixin',
  'new',
  'null',
  'of',
  'on',
  'operator',
  'part',
  'rethrow',
  'return',
  'sealed',
  'show',
  'static',
  'super',
  'switch',
  'sync',
  'this',
  'throw',
  'true',
  'try',
  'typedef',
  'when',
  'while',
  'with',
  'yield',
};

bool _isName(String token) {
  if (token.isEmpty) return false;
  final c = token.codeUnitAt(0);
  return _isWordChar(c) && !(c >= 0x30 && c <= 0x39);
}

/// The names [t] declares: `Type name`, `var name`, `final name`, untyped
/// parameters of function literals (and `catch (e, s)`), and the names in
/// a `var (a, b)` pattern.
Set<String> _declaredNames(List<String> t) {
  final names = <String>{};
  bool name(int i) => i >= 0 && i < t.length && _isName(t[i]);
  for (var i = 0; i < t.length; i++) {
    final w = t[i];
    if (!name(i) || _keywords.contains(w) || _declaring.contains(w)) continue;
    final prev = i > 0 ? t[i - 1] : '';
    final next = i + 1 < t.length ? t[i + 1] : '';
    if (name(i - 1)) {
      if (prev == 'const' || prev == 'new') {
        if (next == '=') names.add(w);
      } else if (!_keywords.contains(prev)) {
        names.add(w); // `Type name`, `var name`, `final name`, ...
      }
    } else if (prev == '>' || prev == '?' || prev == ')') {
      // `List<int> name`, `int? name`, `void Function() name`,
      // `(int, int) name`.
      names.add(w);
    }
  }
  for (var i = 0; i < t.length; i++) {
    final next = i + 1 < t.length ? t[i + 1] : '';
    if (t[i] == ')' &&
        (next == '=>' || next == '{' || next == 'async' || next == 'sync')) {
      var depth = 0, open = -1;
      for (var j = i; j >= 0; j--) {
        if (t[j] == ')') depth++;
        if (t[j] == '(' && --depth == 0) {
          open = j;
          break;
        }
      }
      if (open < 0) continue;
      // A local function with no return type: `format(v) => '$v';`.
      if (name(open - 1) &&
          !_keywords.contains(t[open - 1]) &&
          open >= 2 &&
          const {';', '{', '}'}.contains(t[open - 2])) {
        names.add(t[open - 1]);
      }
      depth = 0;
      for (var k = open + 1; k < i; k++) {
        final s = t[k];
        if (s == '(' || s == '[' || s == '{') depth++;
        if (s == ')' || s == ']' || s == '}') depth--;
        if (depth > 1 || !name(k) || _keywords.contains(s)) continue;
        if (const {'(', ',', '[', '{'}.contains(t[k - 1]) &&
            const {',', ')', ']', '}', '=', ':'}.contains(t[k + 1])) {
          names.add(s);
        }
      }
    } else if ((t[i] == 'var' || t[i] == 'final') &&
        const {'(', '[', '{'}.contains(next)) {
      var depth = 0;
      for (var k = i + 1; k < t.length; k++) {
        final s = t[k];
        if (s == '(' || s == '[' || s == '{') depth++;
        if (s == ')' || s == ']' || s == '}') {
          if (--depth == 0) break;
        }
        if (name(k) &&
            !_keywords.contains(s) &&
            !_memberAccess.contains(t[k - 1])) {
          names.add(s);
        }
      }
    }
  }
  return names;
}

/// The tokens of [src]: names, and operators and brackets; comments,
/// numbers and the text of strings are left out (names that strings
/// interpolate are kept).
List<String> _tokens(String src) {
  final out = <String>[];
  _tokenize(src, 0, src.length, out);
  return out;
}

const _pairs = {'=>', '==', '!=', '>=', '<=', '?.', '??', '..'};

void _tokenize(String src, int i, int end, List<String> out) {
  while (i < end) {
    final c = src.codeUnitAt(i);
    if (_isBlank(c)) {
      i++;
      continue;
    }
    if (c == _slash && i + 1 < end) {
      final d = src.codeUnitAt(i + 1);
      if (d == _slash) {
        while (i < end && src.codeUnitAt(i) != _nl) {
          i++;
        }
        continue;
      }
      if (d == _star) {
        i = _skipBlockComment(src, i);
        if (i < 0) return;
        continue;
      }
    }
    if (c == _sq || c == _dq || (c == _r && _quoteAt(src, i + 1))) {
      i = _stringTokens(src, i, end, out);
      if (i < 0) return;
      continue;
    }
    if (_isWordChar(c)) {
      final start = i;
      while (i < end && _isWordChar(src.codeUnitAt(i))) {
        i++;
      }
      final word = src.substring(start, i);
      if (_isName(word)) out.add(word);
      continue;
    }
    if (i + 1 < end) {
      final pair = src.substring(i, i + 2);
      if (_pairs.contains(pair)) {
        out.add(pair);
        i += 2;
        continue;
      }
    }
    out.add(String.fromCharCode(c));
    i++;
  }
}

/// Past the string literal at [i], adding the names it interpolates to
/// [out]; -1 when it does not end.
int _stringTokens(String src, int i, int end, List<String> out) {
  var raw = false;
  if (src.codeUnitAt(i) == _r) {
    raw = true;
    i++;
  }
  final q = src.codeUnitAt(i);
  final triple =
      i + 2 < end && src.codeUnitAt(i + 1) == q && src.codeUnitAt(i + 2) == q;
  i += triple ? 3 : 1;
  while (i < end) {
    final c = src.codeUnitAt(i);
    if (!raw && c == _bs) {
      i += 2;
      continue;
    }
    if (!raw && c == _dollar && i + 1 < end) {
      final d = src.codeUnitAt(i + 1);
      if (d == _lb) {
        final close = _skipGroup(src, i + 1);
        if (close < 0 || close > end) return -1;
        out.add('(');
        _tokenize(src, i + 2, close - 1, out);
        out.add(')');
        i = close;
        continue;
      }
      if (_isWordChar(d) && d != _dollar && !(d >= 0x30 && d <= 0x39)) {
        var j = i + 1;
        while (j < end &&
            _isWordChar(src.codeUnitAt(j)) &&
            src.codeUnitAt(j) != _dollar) {
          j++;
        }
        out
          ..add(r'$')
          ..add(src.substring(i + 1, j));
        i = j;
        continue;
      }
    }
    if (c == q) {
      if (!triple) return i + 1;
      if (i + 2 < end &&
          src.codeUnitAt(i + 1) == q &&
          src.codeUnitAt(i + 2) == q) {
        return i + 3;
      }
    } else if (c == _nl && !triple) {
      return -1;
    }
    i++;
  }
  return -1;
}
