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
const _dollar = 0x24, _bs = 0x5C;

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
    } else if (c == _sq || c == _dq || (c == _r && _quoteAt(src, i + 1))) {
      i = _skipString(src, i);
      if (i < 0) return -1;
    } else if (_isWordChar(c)) {
      // A word: skip it whole, so an `r` inside it is not a raw string.
      while (i < src.length && _isWordChar(src.codeUnitAt(i))) {
        i++;
      }
    } else {
      i++;
    }
  }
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
