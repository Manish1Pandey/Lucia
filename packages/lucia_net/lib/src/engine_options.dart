// The transport's engine switch, read on every platform. Internal; set
// through `HttpTransport.useNativeSockets` (which also sets the engine's
// connect hook, engine_io.dart).

/// What `HttpTransport.useNativeSockets` was last set to.
bool nativeSocketsEnabled = false;
