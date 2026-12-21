// HPACK, header compression for HTTP/2 (RFC 7541), written for Lucia.
import 'dart:typed_data';

import 'huffman_table.dart';

/// A header block that breaks RFC 7541; a connection error
/// (COMPRESSION_ERROR) for the HTTP/2 layer.
final class HpackError implements Exception {
  /// Creates the error.
  const HpackError(this.message);

  /// What was wrong.
  final String message;

  @override
  String toString() => 'HpackError: $message';
}

/// The static table, RFC 7541 Appendix A (index 1 is element 0).
const List<(String, String)> hpackStaticTable = [
  (':authority', ''),
  (':method', 'GET'),
  (':method', 'POST'),
  (':path', '/'),
  (':path', '/index.html'),
  (':scheme', 'http'),
  (':scheme', 'https'),
  (':status', '200'),
  (':status', '204'),
  (':status', '206'),
  (':status', '304'),
  (':status', '400'),
  (':status', '404'),
  (':status', '500'),
  ('accept-charset', ''),
  ('accept-encoding', 'gzip, deflate'),
  ('accept-language', ''),
  ('accept-ranges', ''),
  ('accept', ''),
  ('access-control-allow-origin', ''),
  ('age', ''),
  ('allow', ''),
  ('authorization', ''),
  ('cache-control', ''),
  ('content-disposition', ''),
  ('content-encoding', ''),
  ('content-language', ''),
  ('content-length', ''),
  ('content-location', ''),
  ('content-range', ''),
  ('content-type', ''),
  ('cookie', ''),
  ('date', ''),
  ('etag', ''),
  ('expect', ''),
  ('expires', ''),
  ('from', ''),
  ('host', ''),
  ('if-match', ''),
  ('if-modified-since', ''),
  ('if-none-match', ''),
  ('if-range', ''),
  ('if-unmodified-since', ''),
  ('last-modified', ''),
  ('link', ''),
  ('location', ''),
  ('max-forwards', ''),
  ('proxy-authenticate', ''),
  ('proxy-authorization', ''),
  ('range', ''),
  ('referer', ''),
  ('refresh', ''),
  ('retry-after', ''),
  ('server', ''),
  ('set-cookie', ''),
  ('strict-transport-security', ''),
  ('transfer-encoding', ''),
  ('user-agent', ''),
  ('vary', ''),
  ('via', ''),
  ('www-authenticate', ''),
];

/// The size of an entry in the table: name + value + 32 (RFC 7541 4.1).
int hpackEntrySize(String name, String value) =>
    name.length + value.length + 32;

// ---- Huffman ----

/// Decoding table: 16 entries per internal tree node, one per nibble.
/// Each entry: bits 0-8 next node, bit 9 emits, bits 10-17 the symbol,
/// bit 18 failure (EOS inside the string).
Int32List? _nibbleTable;

/// Per internal node: whether stopping there is valid padding (the node is
/// on the all-ones path from the root, at most 7 bits deep).
Uint8List? _acceptsPadding;

void _buildHuffman() {
  // Tree: children per node, -1 = none; leaves are stored as -(symbol+2).
  final left = <int>[-1];
  final right = <int>[-1];
  for (var symbol = 0; symbol <= 256; symbol++) {
    final code = huffmanCodes[symbol];
    final length = huffmanLengths[symbol];
    var node = 0;
    for (var bit = length - 1; bit >= 0; bit--) {
      final one = (code >> bit) & 1 == 1;
      final children = one ? right : left;
      if (bit == 0) {
        children[node] = -(symbol + 2);
      } else {
        var next = children[node];
        if (next == -1) {
          next = left.length;
          left.add(-1);
          right.add(-1);
          children[node] = next;
        }
        node = next;
      }
    }
  }
  final nodes = left.length;
  final onesDepth = List<int>.filled(nodes, -1)..[0] = 0;
  // Nodes are created parent-first, so one pass in order fills depths.
  for (var node = 0; node < nodes; node++) {
    final depth = onesDepth[node];
    final next = right[node];
    if (depth >= 0 && next >= 0) onesDepth[next] = depth + 1;
  }
  final accepts = Uint8List(nodes);
  for (var node = 0; node < nodes; node++) {
    final depth = onesDepth[node];
    accepts[node] = depth >= 0 && depth <= 7 ? 1 : 0;
  }
  final table = Int32List(nodes * 16);
  for (var node = 0; node < nodes; node++) {
    for (var nibble = 0; nibble < 16; nibble++) {
      var at = node;
      var entry = 0;
      for (var bit = 3; bit >= 0; bit--) {
        final next = (nibble >> bit) & 1 == 1 ? right[at] : left[at];
        if (next < -1) {
          final symbol = -next - 2;
          if (symbol == 256) {
            entry |= 1 << 18;
            break;
          }
          entry |= (1 << 9) | (symbol << 10);
          at = 0;
        } else {
          at = next;
        }
      }
      table[node * 16 + nibble] = entry | at;
    }
  }
  _nibbleTable = table;
  _acceptsPadding = accepts;
}

/// Decodes Huffman-coded [bytes] from [start] to [end] (RFC 7541 5.2).
String huffmanDecode(Uint8List bytes, int start, int end) {
  if (_nibbleTable == null) _buildHuffman();
  final table = _nibbleTable!;
  // Every symbol is at least 5 bits, so 8 bits give at most 8/5 symbols.
  final out = Uint8List((end - start) * 8 ~/ 5 + 1);
  var length = 0;
  var node = 0;
  for (var i = start; i < end; i++) {
    final byte = bytes[i];
    var entry = table[node * 16 + (byte >> 4)];
    if (entry & (1 << 18) != 0) throw const HpackError('EOS in a string');
    if (entry & (1 << 9) != 0) out[length++] = (entry >> 10) & 0xff;
    node = entry & 0x1ff;
    entry = table[node * 16 + (byte & 0xf)];
    if (entry & (1 << 18) != 0) throw const HpackError('EOS in a string');
    if (entry & (1 << 9) != 0) out[length++] = (entry >> 10) & 0xff;
    node = entry & 0x1ff;
  }
  if (_acceptsPadding![node] == 0) {
    throw const HpackError('bad Huffman padding');
  }
  return String.fromCharCodes(out, 0, length);
}

/// The length in bytes of [value] Huffman-coded.
int huffmanLength(String value) {
  var bits = 0;
  for (var i = 0; i < value.length; i++) {
    bits += huffmanLengths[value.codeUnitAt(i) & 0xff];
  }
  return (bits + 7) >> 3;
}

/// Appends [value] Huffman-coded to [out] (RFC 7541 5.2).
void huffmanEncode(String value, HpackBuffer out) {
  var acc = 0;
  var bits = 0;
  for (var i = 0; i < value.length; i++) {
    final symbol = value.codeUnitAt(i) & 0xff;
    final code = huffmanCodes[symbol];
    final length = huffmanLengths[symbol];
    // At most 7 bits wait in [acc]. A code of up to 24 bits keeps it within
    // 31 bits; the longer codes (25-30 bits, rare control bytes) go in as
    // two pieces, because bit operations on the web are 32-bit.
    if (length > 24) {
      final high = length - 16;
      acc = (acc << high) | (code >> 16);
      bits += high;
      while (bits >= 8) {
        bits -= 8;
        out.addByte((acc >> bits) & 0xff);
      }
      acc &= (1 << bits) - 1;
      acc = (acc << 16) | (code & 0xffff);
      bits += 16;
    } else {
      acc = (acc << length) | code;
      bits += length;
    }
    while (bits >= 8) {
      bits -= 8;
      out.addByte((acc >> bits) & 0xff);
    }
    acc &= (1 << bits) - 1;
  }
  if (bits > 0) {
    // Pad with the most significant bits of EOS (all ones).
    out.addByte(((acc << (8 - bits)) | ((1 << (8 - bits)) - 1)) & 0xff);
  }
}

// ---- Output buffer ----

/// A growable byte buffer the encoder writes into; reused between blocks.
final class HpackBuffer {
  Uint8List _bytes = Uint8List(256);
  int _length = 0;

  /// Bytes written so far.
  int get length => _length;

  /// The bytes written (a view; valid until the next write or [clear]).
  Uint8List get bytes => Uint8List.sublistView(_bytes, 0, _length);

  /// Forgets what was written; keeps the memory.
  void clear() => _length = 0;

  void _ensure(int more) {
    final need = _length + more;
    if (need <= _bytes.length) return;
    var size = _bytes.length * 2;
    while (size < need) {
      size *= 2;
    }
    _bytes = Uint8List(size)..setRange(0, _length, _bytes);
  }

  /// Appends one byte.
  void addByte(int byte) {
    if (_length == _bytes.length) _ensure(1);
    _bytes[_length++] = byte;
  }

  /// Appends the low byte of each code unit of [value].
  void addLatin1(String value) {
    _ensure(value.length);
    final bytes = _bytes;
    var at = _length;
    for (var i = 0; i < value.length; i++) {
      bytes[at++] = value.codeUnitAt(i);
    }
    _length = at;
  }

  /// Appends an integer with an N-bit prefix (RFC 7541 5.1); [first] holds
  /// the bits above the prefix.
  void addInt(int value, int prefixBits, int first) {
    final max = (1 << prefixBits) - 1;
    if (value < max) {
      addByte(first | value);
      return;
    }
    addByte(first | max);
    var rest = value - max;
    while (rest >= 128) {
      addByte((rest & 0x7f) | 0x80);
      rest >>= 7;
    }
    addByte(rest);
  }

  /// Appends a string literal (RFC 7541 5.2), Huffman-coded unless that
  /// is longer.
  void addString(String value) {
    final coded = huffmanLength(value);
    if (coded <= value.length) {
      addInt(coded, 7, 0x80);
      _ensure(coded);
      huffmanEncode(value, this);
    } else {
      addInt(value.length, 7, 0);
      addLatin1(value);
    }
  }
}

// ---- Decoder ----

/// Decodes header blocks (RFC 7541 3, 6). One per connection.
final class HpackDecoder {
  /// Creates a decoder whose dynamic table may grow to [maxTableSize]
  /// bytes (the `SETTINGS_HEADER_TABLE_SIZE` this side sent).
  HpackDecoder({this.maxTableSize = 4096}) : _tableSize = maxTableSize;

  /// The most the peer may set the table size to.
  final int maxTableSize;

  int _tableSize;
  int _size = 0;

  // Newest last.
  final List<(String, String)> _table = [];

  /// The current dynamic table size limit (for tests).
  int get tableSizeLimit => _tableSize;

  /// The bytes the dynamic table holds now (for tests).
  int get tableSize => _size;

  /// The dynamic table, newest first (for tests).
  List<(String, String)> get dynamicTable => _table.reversed.toList();

  /// Decodes [block] (all its HEADERS and CONTINUATION fragments joined)
  /// and calls [onHeader] for each field in order. Throws [HpackError].
  void decode(
    Uint8List block,
    void Function(String name, String value) onHeader,
  ) {
    var at = 0;
    final end = block.length;
    var fieldsSeen = false;

    int readInt(int prefixBits) {
      final max = (1 << prefixBits) - 1;
      var value = block[at++] & max;
      if (value < max) return value;
      var shift = 0;
      while (true) {
        if (at >= end) throw const HpackError('integer cut off');
        final byte = block[at++];
        value += (byte & 0x7f) << shift;
        if (byte & 0x80 == 0) break;
        shift += 7;
        if (shift > 28) throw const HpackError('integer too large');
      }
      return value;
    }

    String readString() {
      if (at >= end) throw const HpackError('string cut off');
      final huffman = block[at] & 0x80 != 0;
      final length = readInt(7);
      if (length > end - at) throw const HpackError('string cut off');
      final start = at;
      at += length;
      return huffman
          ? huffmanDecode(block, start, at)
          : String.fromCharCodes(block, start, at);
    }

    (String, String) entry(int index) {
      if (index == 0) throw const HpackError('index 0');
      if (index <= hpackStaticTable.length) return hpackStaticTable[index - 1];
      final dynamicIndex = index - hpackStaticTable.length - 1;
      if (dynamicIndex >= _table.length) {
        throw HpackError('index $index out of range');
      }
      return _table[_table.length - 1 - dynamicIndex];
    }

    while (at < end) {
      final byte = block[at];
      if (byte & 0x80 != 0) {
        // Indexed field.
        final (name, value) = entry(readInt(7));
        fieldsSeen = true;
        onHeader(name, value);
      } else if (byte & 0x40 != 0) {
        // Literal with incremental indexing.
        final index = readInt(6);
        final name = index == 0 ? readString() : entry(index).$1;
        final value = readString();
        _add(name, value);
        fieldsSeen = true;
        onHeader(name, value);
      } else if (byte & 0x20 != 0) {
        // Dynamic table size update: only before the first field.
        if (fieldsSeen) {
          throw const HpackError('table size update after a field');
        }
        final size = readInt(5);
        if (size > maxTableSize) {
          throw HpackError('table size $size above $maxTableSize');
        }
        _tableSize = size;
        _evict(0);
      } else {
        // Literal without indexing (0000) or never indexed (0001).
        final index = readInt(4);
        final name = index == 0 ? readString() : entry(index).$1;
        final value = readString();
        fieldsSeen = true;
        onHeader(name, value);
      }
    }
  }

  void _add(String name, String value) {
    final size = hpackEntrySize(name, value);
    if (size > _tableSize) {
      // Larger than the table: empties it (RFC 7541 4.4).
      _table.clear();
      _size = 0;
      return;
    }
    _evict(size);
    _table.add((name, value));
    _size += size;
  }

  void _evict(int room) {
    var drop = 0;
    while (_size + room > _tableSize && drop < _table.length) {
      final (name, value) = _table[drop++];
      _size -= hpackEntrySize(name, value);
    }
    if (drop > 0) _table.removeRange(0, drop);
  }
}

// ---- Encoder ----

/// Encodes header blocks (RFC 7541). One per connection.
final class HpackEncoder {
  /// Creates an encoder; its table starts at the default 4096 bytes.
  HpackEncoder();

  static final Map<String, int> _staticFull = {
    for (var i = hpackStaticTable.length - 1; i >= 0; i--)
      '${hpackStaticTable[i].$1}\u0000${hpackStaticTable[i].$2}': i + 1,
  };
  static final Map<String, int> _staticName = {
    for (var i = hpackStaticTable.length - 1; i >= 0; i--)
      hpackStaticTable[i].$1: i + 1,
  };

  int _tableSize = 4096;
  int _size = 0;
  int? _pendingSizeUpdate;
  int _minPendingSize = 4096;

  // Entries oldest first, with their insertion numbers.
  final List<(String, String)> _table = [];
  int _first = 0; // insertion number of _table[0]
  final Map<String, int> _full = {};
  final Map<String, int> _names = {};

  /// The dynamic table, newest first (for tests).
  List<(String, String)> get dynamicTable => _table.reversed.toList();

  /// The bytes the dynamic table holds (for tests).
  int get tableSize => _size;

  /// Sets the table size limit from the peer's `SETTINGS_HEADER_TABLE_SIZE`
  /// (at most 4096 used); the next block starts with a size update.
  void setMaxTableSize(int peerMax) {
    final size = peerMax < 4096 ? peerMax : 4096;
    if (size == _tableSize && _pendingSizeUpdate == null) return;
    if (size < _minPendingSize) _minPendingSize = size;
    _pendingSizeUpdate = size;
  }

  /// Appends one header block for [headers] to [out]. Names must be
  /// lower case. Values of [sensitive] names are never indexed;
  /// `grpc-timeout` (it changes every call) and values over 256 bytes are
  /// sent without indexing.
  void encode(
    Iterable<(String, String)> headers,
    HpackBuffer out, {
    bool Function(String name)? sensitive,
  }) {
    final pending = _pendingSizeUpdate;
    if (pending != null) {
      // The smallest size since the last block first, then the final one
      // (RFC 7541 4.2).
      if (_minPendingSize < pending) {
        out.addInt(_minPendingSize, 5, 0x20);
        _resize(_minPendingSize);
      }
      out.addInt(pending, 5, 0x20);
      _resize(pending);
      _pendingSizeUpdate = null;
      _minPendingSize = pending;
    }
    for (final (name, value) in headers) {
      final key = '$name\u0000$value';
      final staticIndex = _staticFull[key];
      if (staticIndex != null) {
        out.addInt(staticIndex, 7, 0x80);
        continue;
      }
      final inserted = _full[key];
      if (inserted != null) {
        out.addInt(_indexOf(inserted), 7, 0x80);
        continue;
      }
      final nameIndex =
          _staticName[name] ??
          switch (_names[name]) {
            null => 0,
            final n => _indexOf(n),
          };
      final secret = sensitive != null && sensitive(name);
      if (secret || name == 'grpc-timeout' || value.length > 256) {
        // Never indexed for secrets; without indexing for values that
        // change every call or would fill the table.
        out.addInt(nameIndex, 4, secret ? 0x10 : 0);
      } else {
        out.addInt(nameIndex, 6, 0x40);
        _add(name, value, key);
      }
      if (nameIndex == 0) out.addString(name);
      out.addString(value);
    }
  }

  int _indexOf(int insertion) =>
      hpackStaticTable.length + (_first + _table.length - insertion);

  void _add(String name, String value, String key) {
    final size = hpackEntrySize(name, value);
    if (size > _tableSize) {
      _evictAll();
      return;
    }
    while (_size + size > _tableSize) {
      _evictOldest();
    }
    final insertion = _first + _table.length;
    _table.add((name, value));
    _size += size;
    _full[key] = insertion;
    _names[name] = insertion;
  }

  void _evictOldest() {
    final (name, value) = _table.removeAt(0);
    final insertion = _first++;
    _size -= hpackEntrySize(name, value);
    final key = '$name\u0000$value';
    if (_full[key] == insertion) _full.remove(key);
    if (_names[name] == insertion) _names.remove(name);
  }

  void _evictAll() {
    while (_table.isNotEmpty) {
      _evictOldest();
    }
  }

  void _resize(int size) {
    _tableSize = size;
    while (_size > _tableSize) {
      _evictOldest();
    }
  }
}
