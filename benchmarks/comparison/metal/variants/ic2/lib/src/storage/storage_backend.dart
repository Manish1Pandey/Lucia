/// Which browser store `openStorage` uses on the web.
enum WebBackend {
  /// `localStorage`: simplest, about 5 MB per site, reads and writes are
  /// immediate. The default.
  localStorage,

  /// IndexedDB: far more room (hundreds of MB, up to a share of the
  /// disk), loaded into memory once at start so reads stay immediate.
  indexedDb,
}
