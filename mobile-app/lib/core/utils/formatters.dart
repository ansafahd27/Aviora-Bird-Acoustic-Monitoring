import 'package:intl/intl.dart';

/// Display formatting helpers shared across the whole app so that numbers,
/// durations and timestamps always look the same on every screen.
class Formatters {
  const Formatters._();

  static final _dateTime = DateFormat('d MMM yyyy · h:mm a');
  static final _date = DateFormat('d MMM yyyy');
  static final _time = DateFormat('h:mm a');
  static final _fileDateTime = DateFormat('yyyyMMdd_HHmmss');

  // ---------------------------------------------------------------------------
  // Numbers & sizes
  // ---------------------------------------------------------------------------

  /// `1.4 MB`, `820 KB`, `—` for null.
  static String bytes(int? value) {
    if (value == null || value < 0) return '—';
    if (value < 1024) return '$value B';

    const units = ['KB', 'MB', 'GB', 'TB'];
    var size = value / 1024;
    var unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    final decimals = size >= 100 ? 0 : 1;
    return '${size.toStringAsFixed(decimals)} ${units[unit]}';
  }

  static String percent(int? value) =>
      value == null ? '—' : '${value.clamp(0, 100)}%';

  // ---------------------------------------------------------------------------
  // Durations
  // ---------------------------------------------------------------------------

  /// `03:15` for 195 seconds. Used for short recordings and audio tracks.
  static String clock(int totalSeconds) {
    final safe = totalSeconds < 0 ? 0 : totalSeconds;
    final hours = safe ~/ 3600;
    final minutes = (safe % 3600) ~/ 60;
    final seconds = safe % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }

  /// `1 h 30 m`, `12 m`, `45 s`. Used for config summaries.
  static String compactDuration(int totalSeconds) {
    if (totalSeconds <= 0) return '0 s';
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;

    if (hours > 0) {
      return minutes > 0 ? '$hours h $minutes m' : '$hours h';
    }
    if (minutes > 0) {
      return seconds > 0 ? '$minutes m $seconds s' : '$minutes m';
    }
    return '$seconds s';
  }

  /// Minutes-from-midnight to `17:00`.
  static String minutesOfDay(int minutes) {
    final normalised = ((minutes % 1440) + 1440) % 1440;
    final h = (normalised ~/ 60).toString().padLeft(2, '0');
    final m = (normalised % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  // ---------------------------------------------------------------------------
  // Timestamps
  // ---------------------------------------------------------------------------

  static String dateTime(DateTime? value) =>
      value == null ? '—' : _dateTime.format(value.toLocal());

  static String date(DateTime? value) =>
      value == null ? '—' : _date.format(value.toLocal());

  static String time(DateTime? value) =>
      value == null ? '—' : _time.format(value.toLocal());

  /// Filename-safe timestamp used when exporting recordings.
  static String fileStamp(DateTime value) => _fileDateTime.format(value);

  /// `just now`, `4 min ago`, `2 h ago`, `3 d ago`.
  static String relative(DateTime? value) {
    if (value == null) return 'Never';

    final delta = DateTime.now().difference(value.toLocal());
    if (delta.isNegative) return 'just now';
    if (delta.inSeconds < 45) return 'just now';
    if (delta.inMinutes < 60) return '${delta.inMinutes} min ago';
    if (delta.inHours < 24) return '${delta.inHours} h ago';
    if (delta.inDays < 7) return '${delta.inDays} d ago';
    return date(value);
  }

  /// Minutes between now and [value], or null when the value is missing.
  static int? minutesSince(DateTime? value) {
    if (value == null) return null;
    return DateTime.now().difference(value.toLocal()).inMinutes;
  }
}
