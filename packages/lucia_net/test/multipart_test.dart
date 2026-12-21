// FR-51: Lucia's own multipart/form-data encoder, byte for byte, and the
// upload progress it reports. Runs on the VM and in the browser.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/src/body.dart';

/// Records what `Net` hands the transport, body bytes included.
final class Recorder implements Transport {
  final requests = <TransportRequest>[];
  final bodies = <List<int>>[];

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requests.add(request);
    final bytes = <int>[];
    await request.body?.forEach(bytes.addAll);
    bodies.add(bytes);
    return TransportResponse(
      status: 200,
      headers: const {'content-type': 'application/json'},
      body: Stream.value(utf8.encode('{}')),
      contentLength: 2,
    );
  }

  @override
  void close() {}
}

/// The body the encoder must produce for [boundary].
List<int> expected(
  String boundary,
  Map<String, String> fields,
  List<(String field, String filename, String type, List<int> bytes)> files,
) => [
  for (final MapEntry(:key, :value) in fields.entries)
    ...utf8.encode(
      '--$boundary\r\n'
      'content-disposition: form-data; name="$key"\r\n'
      '\r\n'
      '$value\r\n',
    ),
  for (final (field, filename, type, bytes) in files) ...[
    ...utf8.encode(
      '--$boundary\r\n'
      'content-disposition: form-data; name="$field"; filename="$filename"\r\n'
      'content-type: $type\r\n'
      '\r\n',
    ),
    ...bytes,
    13,
    10,
  ],
  ...utf8.encode('--$boundary--\r\n'),
];

String boundaryOf(TransportRequest request) {
  final type = request.headers['content-type']!;
  expect(type, startsWith('multipart/form-data; boundary='));
  return type.substring('multipart/form-data; boundary='.length);
}

void main() {
  late Recorder recorder;
  late Net net;

  setUp(() {
    Lucia.logger = Logger(level: LogLevel.off);
    recorder = Recorder();
    net = Net(
      baseUrl: 'https://api.test',
      transport: recorder,
      retry: const RetryPolicy(times: 0),
    );
  });

  test('fields then files, CRLF framing, exact bytes and length', () async {
    final photo = List<int>.generate(1000, (i) => i % 256);
    final notes = utf8.encode('line 1\r\nline 2\n--not-a-boundary--\r\n');
    final progress = <(int, int?)>[];
    await net.post<Object?>(
      '/upload',
      form: {'title': 'Café ☕', 'empty': ''},
      files: [
        FormFile('photo', photo, filename: 'cat.png', contentType: 'image/png'),
        FormFile.stream(
          'notes',
          Stream.fromIterable([notes.sublist(0, 5), notes.sublist(5)]),
          notes.length,
          filename: 'notes.txt',
          contentType: 'text/plain; charset=utf-8',
        ),
      ],
      onSend: (sent, total) => progress.add((sent, total)),
    );
    final request = recorder.requests.single;
    final boundary = boundaryOf(request);
    final body = expected(
      boundary,
      {'title': 'Café ☕', 'empty': ''},
      [
        ('photo', 'cat.png', 'image/png', photo),
        ('notes', 'notes.txt', 'text/plain; charset=utf-8', notes),
      ],
    );
    expect(recorder.bodies.single, body);
    expect(request.contentLength, body.length);
    expect(request.method, 'POST');
    // Progress moves forward and ends at the exact total.
    expect(progress.last, (body.length, body.length));
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i].$1, greaterThan(progress[i - 1].$1));
    }
  });

  test('files only: no field parts', () async {
    await net.post<Object?>(
      '/upload',
      files: [
        FormFile('f', const [1, 2, 3], filename: 'a'),
      ],
    );
    final boundary = boundaryOf(recorder.requests.single);
    expect(
      recorder.bodies.single,
      expected(boundary, const {}, [
        ('f', 'a', 'application/octet-stream', const [1, 2, 3]),
      ]),
    );
  });

  test('names and file names cannot break the header', () async {
    await net.post<Object?>(
      '/upload',
      form: {'a"b\r\nc': 'v'},
      files: [
        FormFile('x\ny', const [9], filename: 'evil".txt\r\nx: y'),
      ],
    );
    final boundary = boundaryOf(recorder.requests.single);
    final text = latin1.decode(recorder.bodies.single);
    expect(text, contains('name="a%22b%0D%0Ac"\r\n'));
    expect(
      text,
      contains('name="x%0Ay"; filename="evil%22.txt%0D%0Ax: y"\r\n'),
    );
    // Every line break in the body is part of the framing.
    expect('\r\n'.allMatches(text).length, 10);
    expect(text, endsWith('--$boundary--\r\n'));
  });

  test('a fresh random boundary per request', () async {
    for (var i = 0; i < 20; i++) {
      await net.post<Object?>(
        '/upload',
        files: [
          FormFile('f', const [1], filename: 'a'),
        ],
      );
    }
    final boundaries = recorder.requests.map(boundaryOf).toSet();
    expect(boundaries, hasLength(20));
    for (final b in boundaries) {
      // RFC 2046: 1 to 70 characters, here `lucia-` and 24 of [0-9a-z].
      expect(b, matches(RegExp(r'^lucia-[0-9a-z]{24}$')));
    }
  });

  group('ProgressBody', () {
    test('counts bytes as they are read', () async {
      final seen = <(int, int?)>[];
      final body = ProgressBody(
        Stream.fromIterable([
          [1, 2],
          [3],
          [4, 5, 6],
        ]),
        6,
        (sent, total) => seen.add((sent, total)),
      );
      expect(await body.expand((c) => c).toList(), [1, 2, 3, 4, 5, 6]);
      expect(seen, [(2, 6), (3, 6), (6, 6)]);
    });

    test('a transport report moves forward only, capped at the total', () {
      final seen = <int>[];
      final body = ProgressBody(
        const Stream.empty(),
        100,
        (sent, _) => seen.add(sent),
      );
      body
        ..report(0)
        ..report(40)
        ..report(40)
        ..report(30)
        ..report(100)
        ..report(250);
      expect(seen, [0, 40, 100]);
    });
  });
}
