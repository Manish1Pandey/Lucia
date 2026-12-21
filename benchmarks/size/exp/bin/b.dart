// B: getter with `_crashes != null ? logger : null` (current lucia pattern) vs hook.
class Logger { Logger(this.n); final String n; bool enabled() { print('MARK_B_LOGGER_ENABLED'); return n.length > 3; } }
abstract final class L {
  static Object? _crashes;
  static set crashes(Object? v) => _crashes = v;
  static Logger? _logger;
  static Logger get logger => _logger ??= Logger('x');
  static Logger? get core => _logger ?? (_crashes != null ? logger : null);
}
bool _reportable() => L._logger != null;
void main(List<String> a) {
  final r = L.core?.enabled() ?? false;
  if (_reportable()) print('MARK_B_REPORT');
  print(r);
}
