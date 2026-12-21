// Counters read by the scripted session: builds per widget kind and the
// time from main() to the first frame.

abstract final class Metrics {
  static final Stopwatch sinceStart = Stopwatch();
  static Duration? firstFrame;
  static final Map<String, int> builds = {};

  static void build(String name) => builds[name] = (builds[name] ?? 0) + 1;

  static void reset() => builds.clear();
}
