import 'dart:collection';

/// A cached GET response (FR-51).
final class CacheEntry {
  /// Creates an entry.
  const CacheEntry({
    required this.status,
    required this.headers,
    required this.body,
    required this.storedAt,
  });

  /// The status code.
  final int status;

  /// The response headers, lower-case names.
  final Map<String, String> headers;

  /// The body bytes.
  final List<int> body;

  /// When it was stored.
  final DateTime storedAt;

  /// The `ETag` header, for revalidation.
  String? get etag => headers['etag'];

  /// The `Last-Modified` header, for revalidation.
  String? get lastModified => headers['last-modified'];

  /// A JSON-ready map, for caches that write to disk.
  Map<String, Object?> toJson() => {
    'status': status,
    'headers': headers,
    'body': body,
    'storedAt': storedAt.toIso8601String(),
  };

  /// Reads [toJson]'s map back.
  factory CacheEntry.fromJson(Map<String, Object?> json) => CacheEntry(
    status: json['status']! as int,
    headers: (json['headers']! as Map).cast<String, String>(),
    body: (json['body']! as List).cast<int>(),
    storedAt: DateTime.parse(json['storedAt']! as String),
  );
}

/// Where `Net` keeps GET responses (FR-51). Implement it to keep them on
/// disk or in a database.
abstract interface class NetCache {
  /// The entry for [key], or null.
  Future<CacheEntry?> read(String key);

  /// Stores [entry] under [key].
  Future<void> write(String key, CacheEntry entry);

  /// Forgets [key].
  Future<void> remove(String key);

  /// Forgets everything (e.g. on sign-out).
  Future<void> clear();
}

/// Keeps the last [maxEntries] responses in memory (FR-51).
final class MemoryNetCache implements NetCache {
  /// Creates a cache holding up to [maxEntries] responses.
  MemoryNetCache({this.maxEntries = 100}) {
    if (maxEntries < 1) throw ArgumentError.value(maxEntries, 'maxEntries');
  }

  /// The most entries kept; the least recently used goes first.
  final int maxEntries;
  final LinkedHashMap<String, CacheEntry> _entries = LinkedHashMap();

  /// How many entries are kept.
  int get length => _entries.length;

  @override
  Future<CacheEntry?> read(String key) async {
    final entry = _entries.remove(key);
    if (entry != null) _entries[key] = entry; // most recently used
    return entry;
  }

  @override
  Future<void> write(String key, CacheEntry entry) async {
    _entries.remove(key);
    _entries[key] = entry;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  @override
  Future<void> remove(String key) async => _entries.remove(key);

  @override
  Future<void> clear() async => _entries.clear();
}
