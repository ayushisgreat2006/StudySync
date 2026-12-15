/// Pure time helpers. Kept free of plugins so they are easy to unit test.

class DurationFormat {
  const DurationFormat._();

  /// 3725000 ms -> "01:02:05"
  static String clock(int milliseconds) {
    final int totalSeconds = (milliseconds < 0 ? 0 : milliseconds) ~/ 1000;
    final int h = totalSeconds ~/ 3600;
    final int m = (totalSeconds % 3600) ~/ 60;
    final int s = totalSeconds % 60;
    return '${_two(h)}:${_two(m)}:${_two(s)}';
  }

  /// Compact label for lists: "1h 2m", "12m", "9s".
  static String compact(int seconds) {
    if (seconds <= 0) return '0m';
    final int h = seconds ~/ 3600;
    final int m = (seconds % 3600) ~/ 60;
    if (h > 0) return m > 0 ? '${h}h ${m}m' : '${h}h';
    if (m > 0) return '${m}m';
    return '${seconds}s';
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}

class LocalDate {
  const LocalDate._();

  /// Local calendar day as YYYY-MM-DD.
  static String key(DateTime when) {
    final DateTime d = when.toLocal();
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  static String today() => key(DateTime.now());

  static DateTime parseKey(String key) {
    final List<String> parts = key.split('-');
    return DateTime(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
  }

  static String shift(String key, int days) {
    final DateTime base = parseKey(key);
    return LocalDate.key(base.add(Duration(days: days)));
  }

  static int daysBetween(String from, String to) {
    final DateTime a = parseKey(from);
    final DateTime b = parseKey(to);
    return b.difference(a).inDays;
  }
}

/// Clock skew helper: the server is the source of truth for time.
class ServerClock {
  ServerClock();

  int _offsetMs = 0;

  void sync(int serverNowMs) {
    _offsetMs = serverNowMs - DateTime.now().millisecondsSinceEpoch;
  }

  int get nowMs => DateTime.now().millisecondsSinceEpoch + _offsetMs;

  /// Elapsed ms of a server timer, computed from serverNow - startedAt.
  int elapsedFor({required int? startedAtMs, required int accumulatedMs, required bool running}) {
    if (!running || startedAtMs == null) return accumulatedMs;
    final int delta = nowMs - startedAtMs;
    return accumulatedMs + (delta < 0 ? 0 : delta);
  }
}
