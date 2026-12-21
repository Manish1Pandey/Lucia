// The web stand-in for native_probe_io.dart (see native_probe.dart).

/// No native engine on the web.
int? nativeLiveCount() => null;

/// No fds on the web.
int openFdCount() => 0;
