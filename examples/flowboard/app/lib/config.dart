/// Where the API is: `--dart-define=FLOWBOARD_API=https://...`.
const apiBase = String.fromEnvironment(
  'FLOWBOARD_API',
  defaultValue: 'http://127.0.0.1:8080',
);
