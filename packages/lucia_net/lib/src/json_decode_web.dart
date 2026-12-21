import 'dart:convert';
import 'dart:typed_data';

import 'json_fast.dart' show JsonElementReader;

final Converter<List<int>, Object?> _sdk = utf8.decoder.fuse(
  const JsonDecoder(),
);

/// Decodes a whole UTF-8 JSON body. On the web the SDK's decoder hands
/// the text to the browser's native `JSON.parse`, which no Dart-written
/// parser beats.
Object? decodeUtf8Json(Uint8List bytes) => _sdk.convert(bytes);

/// No isolates to share the work with on the web: always null.
Future<Object?>? decodeUtf8JsonInParallel(Uint8List bytes) => null;

/// The browser's `JSON.parse` on the whole body beats reading it element
/// by element in Dart: always null.
JsonElementReader? jsonElementReader(
  int length,
  void Function(Object? element) onElement,
) => null;
