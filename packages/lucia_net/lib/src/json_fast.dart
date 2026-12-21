import 'dart:typed_data';

/// A one-pass UTF-8 JSON decoder for a body that is already whole.
///
/// It gives the same value as `utf8.decoder.fuse(JsonDecoder()).convert`
/// (maps are `Map<String, dynamic>`, lists `List<dynamic>`, numbers `int`
/// or `double` alike), faster on the VM: it reads the bytes in place
/// instead of through the SDK's chunked parser, keeps one `String` per
/// distinct short object key (20,000 objects with the same keys make 7
/// strings, not 140,000, and their hash codes are computed once), and
/// turns ASCII text into strings without a decoding pass.
///
/// Anything it does not take on the fast path (invalid JSON, malformed
/// UTF-8, a leading byte-order mark, `-0`, an integer of more than 18
/// digits, nesting deeper than 512) makes it return [jsonFallback]; the
/// caller then decodes with the SDK, so values and errors stay exactly the
/// SDK's.
Object? fastJsonDecode(Uint8List bytes) {
  if (bytes.isEmpty) return jsonFallback;
  final parser = _Parser(bytes);
  try {
    final value = parser._value(0);
    parser._skipSpace();
    return parser._i == bytes.length ? value : jsonFallback;
  } on _Bail {
    return jsonFallback;
  } on RangeError {
    // Ran off the end: the body stops inside a value.
    return jsonFallback;
  }
}

/// Decodes [bytes] as the inside of a JSON array (`1, {"a": 2}, [3]`):
/// one or more values with commas between, as [fastJsonDecode] does, into
/// a growable list; or [jsonFallback].
Object? fastJsonDecodeElements(Uint8List bytes) {
  if (bytes.isEmpty) return jsonFallback;
  final parser = _Parser(bytes);
  final list = <dynamic>[];
  try {
    while (true) {
      list.add(parser._value(1));
      parser._skipSpace();
      if (parser._i == bytes.length) return list;
      if (bytes[parser._i++] != 0x2c) return jsonFallback;
    }
  } on _Bail {
    return jsonFallback;
  } on RangeError {
    return jsonFallback;
  }
}

/// What [fastJsonDecode] returns when the SDK has to decide.
final Object jsonFallback = Object();

/// Reads a body that is one JSON array element by element, while it
/// arrives ([read]) or once it is whole ([finish]), and gives each element
/// to its callback as soon as the element and the comma or bracket after
/// it are in. The caller can turn each one into a model and drop it, so
/// the whole decoded tree is never held at once, and on a slow link the
/// decoding is done by the time the last byte comes.
///
/// Every call gets the body so far from its first byte (a longer view of
/// the same bytes each time), so positions stay valid between calls. The
/// callback must not throw.
///
/// When the fast path cannot take the body (not an array, invalid JSON,
/// or anything [fastJsonDecode] hands to the SDK) [finish] returns false
/// after [count] elements were given; the caller then decodes the whole
/// body with the SDK (its value or its error) and takes the elements from
/// [count] on.
final class JsonElementReader {
  /// A reader for a body of about [length] bytes.
  JsonElementReader(int length, this._onElement)
    : _parser = _Parser._sized(Uint8List(0), _slotsFor(length));

  final void Function(Object? element) _onElement;
  final _Parser _parser;

  /// Where the next element (or, before the first call, the body) starts.
  int _at = 0;

  /// 0: before `[`; 1: inside the array; 2: after `]`; -1: the fast path
  /// gave up.
  int _state = 0;

  /// Set when an element is so long that reading it again on every call
  /// would cost too much: the rest waits for [finish].
  bool _waitForEnd = false;

  /// Elements given to the callback so far.
  int count = 0;

  /// An element still incomplete past this many bytes is read at the end.
  static const _maxPending = 1 << 20;

  /// Gives every element of [bytes] (the body so far) that is complete.
  void read(Uint8List bytes) {
    if (_state < 0 || _state == 2 || _waitForEnd) return;
    _parser._partial = true;
    _step(bytes);
  }

  /// Gives the remaining elements of the whole body [bytes]. True when the
  /// body was one JSON array, every element was given and nothing but
  /// white space follows it.
  bool finish(Uint8List bytes) {
    _parser._partial = false;
    if (_state >= 0 && _state != 2) _step(bytes);
    if (_state != 2) return false;
    final p = _parser
      .._b = bytes
      .._i = _at;
    p._skipSpace();
    return p._i == bytes.length;
  }

  void _step(Uint8List bytes) {
    final p = _parser.._b = bytes;
    try {
      if (_state == 0) {
        p._i = 0;
        p._skipSpace();
        if (bytes[p._i] != 0x5b) throw _bail;
        p._i++;
        p._skipSpace();
        if (bytes[p._i] == 0x5d) {
          _at = p._i + 1;
          _state = 2;
          return;
        }
        _at = p._i;
        _state = 1;
      }
      while (true) {
        p._i = _at;
        final value = p._value(1);
        p._skipSpace();
        final next = bytes[p._i++];
        if (next == 0x2c) {
          _at = p._i;
        } else if (next == 0x5d) {
          _at = p._i;
          _state = 2;
        } else {
          throw _bail;
        }
        count++;
        _onElement(value);
        if (_state == 2) return;
      }
    } on RangeError {
      // The element at [_at] is not all here yet.
      if (bytes.length - _at > _maxPending) _waitForEnd = true;
    } on _Bail {
      _state = -1;
    }
  }
}

final class _Bail {
  const _Bail();
}

const _bail = _Bail();

/// Deeper nesting goes to the SDK, whose parser does not recurse.
const _maxDepth = 512;

/// Slots of the string cache (a power of two) and the longest string it
/// keeps.
const _cacheSlots = 1024;

/// A small body gets a small cache: one slot per 64 bytes, at least 16.
int _slotsFor(int length) {
  var slots = 16;
  while (slots < _cacheSlots && slots * 64 < length) {
    slots <<= 1;
  }
  return slots;
}

const _maxCachedKey = 24;

/// 10^0 to 10^22, every one an exact double.
const List<double> _pow10 = [
  1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, //
  1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22,
];

final class _Parser {
  _Parser(Uint8List b) : this._sized(b, _slotsFor(b.length));

  _Parser._sized(this._b, int slots)
    : _mask = slots - 1,
      _keys = List<String?>.filled(slots, null),
      _keyAt = Int32List(slots);

  final int _mask;

  /// The bytes; a [JsonElementReader] swaps in a longer view of the same
  /// body as it arrives.
  Uint8List _b;
  int _i = 0;

  /// Whether [_b] may be only the start of the body (more is coming).
  bool _partial = false;

  /// Short ASCII strings seen so far, by a hash of their bytes.
  final List<String?> _keys;

  /// Where each cached string's bytes start in [_b] (its length is the
  /// string's).
  final Int32List _keyAt;

  /// Code points of a string with escapes or non-ASCII text.
  final List<int> _units = <int>[];

  void _skipSpace() {
    final b = _b;
    var i = _i;
    while (i < b.length) {
      final c = b[i];
      if (c != 0x20 && c != 0x0a && c != 0x0d && c != 0x09) break;
      i++;
    }
    _i = i;
  }

  Object? _value(int depth) {
    _skipSpace();
    final b = _b;
    switch (b[_i]) {
      case 0x7b: // {
        if (depth >= _maxDepth) throw _bail;
        _i++;
        final map = <String, dynamic>{};
        _skipSpace();
        if (b[_i] == 0x7d) {
          _i++;
          return map;
        }
        while (true) {
          if (b[_i] != 0x22) throw _bail;
          _i++;
          final key = _key();
          _skipSpace();
          if (b[_i] != 0x3a) throw _bail;
          _i++;
          map[key] = _value(depth + 1);
          _skipSpace();
          final next = b[_i++];
          if (next == 0x2c) {
            _skipSpace();
            continue;
          }
          if (next == 0x7d) return map;
          throw _bail;
        }
      case 0x5b: // [
        if (depth >= _maxDepth) throw _bail;
        _i++;
        final list = <dynamic>[];
        _skipSpace();
        if (b[_i] == 0x5d) {
          _i++;
          return list;
        }
        while (true) {
          list.add(_value(depth + 1));
          _skipSpace();
          final next = b[_i++];
          if (next == 0x2c) continue;
          if (next == 0x5d) return list;
          throw _bail;
        }
      case 0x22: // "
        _i++;
        return _key();
      case 0x74: // true
        if (b[_i + 1] == 0x72 && b[_i + 2] == 0x75 && b[_i + 3] == 0x65) {
          _i += 4;
          return true;
        }
        throw _bail;
      case 0x66: // false
        if (b[_i + 1] == 0x61 &&
            b[_i + 2] == 0x6c &&
            b[_i + 3] == 0x73 &&
            b[_i + 4] == 0x65) {
          _i += 5;
          return false;
        }
        throw _bail;
      case 0x6e: // null
        if (b[_i + 1] == 0x75 && b[_i + 2] == 0x6c && b[_i + 3] == 0x6c) {
          _i += 4;
          return null;
        }
        throw _bail;
      default:
        return _number();
    }
  }

  /// A string (an object key or a value), after its opening quote: a
  /// short ASCII one without escapes is looked up in the cache, so a key
  /// repeated in every object, or a value repeated across them, is one
  /// string.
  String _key() {
    final b = _b;
    final start = _i;
    var j = start;
    var hash = 0;
    while (true) {
      final c = b[j];
      if (c == 0x22) break;
      if (c < 0x20 || c >= 0x80 || c == 0x5c) return _slowString(start);
      hash = (hash * 31 + c) & 0x3fffffff;
      j++;
    }
    _i = j + 1;
    final length = j - start;
    if (length > _maxCachedKey) return String.fromCharCodes(b, start, j);
    final slot = (hash ^ (hash >> 11)) & _mask;
    final cached = _keys[slot];
    if (cached != null && cached.length == length) {
      final at = _keyAt[slot];
      var k = 0;
      while (k < length && b[at + k] == b[start + k]) {
        k++;
      }
      if (k == length) return cached;
    }
    final key = String.fromCharCodes(b, start, j);
    _keys[slot] = key;
    _keyAt[slot] = start;
    return key;
  }

  /// A string with escapes or non-ASCII text, from [start] (after the
  /// opening quote). UTF-8 is checked as strictly as `utf8.decode` does
  /// (no overlong forms, no encoded surrogates, nothing past U+10FFFF).
  String _slowString(int start) {
    final b = _b;
    final units = _units..clear();
    var j = start;
    while (true) {
      final c = b[j];
      if (c == 0x22) break;
      if (c < 0x20) throw _bail;
      if (c < 0x80) {
        if (c != 0x5c) {
          units.add(c);
          j++;
          continue;
        }
        final e = b[j + 1];
        j += 2;
        switch (e) {
          case 0x22 || 0x5c || 0x2f:
            units.add(e);
          case 0x62:
            units.add(0x08);
          case 0x66:
            units.add(0x0c);
          case 0x6e:
            units.add(0x0a);
          case 0x72:
            units.add(0x0d);
          case 0x74:
            units.add(0x09);
          case 0x75:
            var u = 0;
            for (var k = 0; k < 4; k++) {
              final h = b[j + k];
              final int d;
              if (h >= 0x30 && h <= 0x39) {
                d = h - 0x30;
              } else if (h >= 0x61 && h <= 0x66) {
                d = h - 0x57;
              } else if (h >= 0x41 && h <= 0x46) {
                d = h - 0x37;
              } else {
                throw _bail;
              }
              u = u * 16 + d;
            }
            j += 4;
            // A code unit, as the SDK keeps it: 😀 makes a pair,
            // a lone surrogate stays one.
            units.add(u);
          default:
            throw _bail;
        }
        continue;
      }
      // Multi-byte UTF-8.
      final int count, min;
      var cp = 0;
      if (c >= 0xc2 && c <= 0xdf) {
        count = 1;
        min = 0x80;
        cp = c & 0x1f;
      } else if (c >= 0xe0 && c <= 0xef) {
        count = 2;
        min = 0x800;
        cp = c & 0x0f;
      } else if (c >= 0xf0 && c <= 0xf4) {
        count = 3;
        min = 0x10000;
        cp = c & 0x07;
      } else {
        throw _bail;
      }
      for (var k = 1; k <= count; k++) {
        final n = b[j + k];
        if (n & 0xc0 != 0x80) throw _bail;
        cp = (cp << 6) | (n & 0x3f);
      }
      if (cp < min || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff)) {
        throw _bail;
      }
      if (cp == 0xfeff) {
        // The SDK's decoder may drop a byte-order mark: let it decide.
        throw _bail;
      }
      j += count + 1;
      if (cp > 0xffff) {
        cp -= 0x10000;
        units
          ..add(0xd800 | (cp >> 10))
          ..add(0xdc00 | (cp & 0x3ff));
      } else {
        units.add(cp);
      }
    }
    _i = j + 1;
    return String.fromCharCodes(units);
  }

  /// A number: `int` when it has no fraction or exponent, else `double`.
  Object _number() {
    final b = _b;
    final end = b.length;
    final start = _i;
    var j = start;
    final negative = b[j] == 0x2d;
    if (negative) j++;
    var c = b[j];
    if (c < 0x30 || c > 0x39) throw _bail;
    var value = 0;
    if (c == 0x30) {
      j++;
    } else {
      while (c >= 0x30 && c <= 0x39) {
        value = value * 10 + (c - 0x30);
        j++;
        if (j == end) break;
        c = b[j];
      }
    }
    var digits = j - start - (negative ? 1 : 0);
    var isDouble = false;
    // The value is [value] × 10^[scale] while [digits] stays small.
    var scale = 0;
    if (j < end && b[j] == 0x2e) {
      isDouble = true;
      j++;
      // Past the end: a RangeError (the number may go on in bytes not
      // here yet).
      if (b[j] < 0x30 || b[j] > 0x39) throw _bail;
      while (j < end && (c = b[j]) >= 0x30 && c <= 0x39) {
        if (digits < 19) value = value * 10 + (c - 0x30);
        digits++;
        scale--;
        j++;
      }
    }
    if (j < end && (b[j] | 0x20) == 0x65) {
      isDouble = true;
      j++;
      var expNegative = false;
      if (j < end && (b[j] == 0x2b || b[j] == 0x2d)) {
        expNegative = b[j] == 0x2d;
        j++;
      }
      // Past the end: a RangeError (the number may go on in bytes not
      // here yet).
      if (b[j] < 0x30 || b[j] > 0x39) throw _bail;
      var exp = 0;
      while (j < end && (c = b[j]) >= 0x30 && c <= 0x39) {
        if (exp < 100000) exp = exp * 10 + (c - 0x30);
        j++;
      }
      scale += expNegative ? -exp : exp;
    }
    // While the body arrives, a number that ends where the bytes end may
    // go on in bytes not here yet.
    if (_partial && j == end) throw RangeError.index(j, b);
    _i = j;
    if (!isDouble) {
      // Up to 18 digits fit an int exactly; -0 and longer integers are
      // the SDK's call (-0.0, or a double past 64 bits).
      if (digits > 18 || (negative && value == 0)) throw _bail;
      return negative ? -value : value;
    }
    // Up to 15 digits and a power of ten up to 22 are both exact doubles,
    // so one IEEE multiply or divide rounds correctly (the classic fast
    // path); anything else goes through double.parse. Either way the
    // value is the correctly rounded one, as the SDK's.
    if (digits <= 15 && scale >= -22 && scale <= 22) {
      final m = value.toDouble();
      final r = scale < 0 ? m / _pow10[-scale] : m * _pow10[scale];
      return negative ? -r : r;
    }
    return double.parse(String.fromCharCodes(b, start, j));
  }
}
