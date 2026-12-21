// B2: hook version.
class Logger { Logger(this.n); final String n; bool enabled() { print('MARK_B2_LOGGER_ENABLED'); return n.length > 3; } }
abstract final class L {
  static Object? _crashes;
  static set crashes(Object? v) { _crashes = v; if (v != null) _crashLogger ??= _forCrashes; }
  static Logger? Function()? _crashLogger;
  static Logger? _forCrashes() => _crashes != null ? logger : null;
  static Logger? _logger;
  static Logger get logger => _logger ??= Logger('x');
  static Logger? get core => _logger ?? _crashLogger?.call();
}
bool _reportable() => L._logger != null;
void main(List<String> a) {
  final r = L.core?.enabled() ?? false;
  if (_reportable()) print('MARK_B2_REPORT');
  print(r);
}
