// The socket-level suites again with the opt-in native engine switched on
// (`HttpTransport.useNativeSockets = true`), so every case runs on both
// engines: the default run of each file uses dart:io sockets, this one the
// native engine for plain http on macOS, iOS, Android and Linux.
@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_net/lucia_net.dart';

import 'engine_io_security_test.dart' as engine_io_security;
import 'engine_io_test.dart' as engine_io;
import 'engine_wire_review_test.dart' as engine_wire_review;
import 'http_transport_test.dart' as http_transport;
import 'net_json_stream_test.dart' as net_json_stream;
import 'net_redirect_test.dart' as net_redirect;
import 'net_security_io_test.dart' as net_security_io;
import 'net_share_in_flight_test.dart' as net_share_in_flight;

void main() {
  setUp(() => HttpTransport.useNativeSockets = true);
  tearDown(() => HttpTransport.useNativeSockets = false);
  group('native engine', () {
    group('engine_io', engine_io.main);
    group('engine_io_security', engine_io_security.main);
    group('engine_wire_review', engine_wire_review.main);
    group('http_transport', http_transport.main);
    group('net_json_stream', net_json_stream.main);
    group('net_redirect', net_redirect.main);
    group('net_security_io', net_security_io.main);
    group('net_share_in_flight', net_share_in_flight.main);
  });
}
