import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// A calendar "log day" (no time, no zone). A log day starts at the user's
/// daily cutoff time in their IANA time zone.
class LogDay implements Comparable<LogDay> {
  LogDay(int year, int month, int day)
    : _utc = DateTime.utc(year, month, day);

  LogDay._(this._utc);

  factory LogDay.parse(String key) {
    final p = key.split('-');
    if (p.length != 3) throw FormatException('日期格式錯誤：$key');
    return LogDay(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
  }

  // Calendar arithmetic is done on a UTC date so DST never shifts a day.
  final DateTime _utc;

  int get year => _utc.year;
  int get month => _utc.month;
  int get day => _utc.day;
  int get weekday => _utc.weekday;

  LogDay addDays(int n) => LogDay._(DateTime.utc(year, month, day + n));

  /// Whole calendar days from [other] to this day.
  int difference(LogDay other) => _utc.difference(other._utc).inDays;

  String get key =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  String get label => '$month/$day（${_weekdays[weekday - 1]}）';
  String get shortLabel => '$month/$day';

  @override
  int compareTo(LogDay other) => _utc.compareTo(other._utc);
  bool operator <(LogDay o) => compareTo(o) < 0;
  bool operator >(LogDay o) => compareTo(o) > 0;
  bool operator <=(LogDay o) => compareTo(o) <= 0;
  bool operator >=(LogDay o) => compareTo(o) >= 0;

  @override
  bool operator ==(Object other) => other is LogDay && other._utc == _utc;
  @override
  int get hashCode => _utc.hashCode;
  @override
  String toString() => key;
}

/// Maps instants to log days for one time zone + cutoff. Shared by every
/// platform; contains no Flutter or database code.
class DayClock {
  DayClock(this.location, this.cutoffMinutes)
    : assert(cutoffMinutes >= 0 && cutoffMinutes < 1440);

  factory DayClock.of(String timeZone, int cutoffMinutes) {
    return DayClock(locationOf(timeZone), cutoffMinutes);
  }

  /// 'UTC' is always accepted even though the bundled database lists it
  /// under other names (Etc/UTC).
  static tz.Location locationOf(String timeZone) {
    ensureTimeZones();
    return timeZone == 'UTC' ? tz.UTC : tz.getLocation(timeZone);
  }

  final tz.Location location;
  final int cutoffMinutes;

  static bool _loaded = false;
  static void ensureTimeZones() {
    if (_loaded) return;
    tzdata.initializeTimeZones();
    _loaded = true;
  }

  static List<String> get zoneNames {
    ensureTimeZones();
    return {'UTC', ...tz.timeZoneDatabase.locations.keys}.toList()..sort();
  }

  static bool isValidZone(String name) {
    ensureTimeZones();
    return name == 'UTC' || tz.timeZoneDatabase.locations.containsKey(name);
  }

  /// The log day an instant belongs to: local wall time before the cutoff
  /// still counts as the previous calendar day.
  LogDay dayOf(DateTime instant) {
    final local = tz.TZDateTime.from(instant, location);
    final minutes = local.hour * 60 + local.minute;
    final day = LogDay(local.year, local.month, local.day);
    return minutes < cutoffMinutes ? day.addDays(-1) : day;
  }

  /// First instant of [day] (UTC). Built from calendar fields, so a DST day is
  /// 23 or 25 hours long instead of being forced to 24.
  DateTime startOf(LogDay day) => tz.TZDateTime(
    location,
    day.year,
    day.month,
    day.day,
    cutoffMinutes ~/ 60,
    cutoffMinutes % 60,
  ).toUtc();

  DateTime endOf(LogDay day) => startOf(day.addDays(1));

  /// Wall-clock time in the configured zone.
  tz.TZDateTime local(DateTime instant) => tz.TZDateTime.from(instant, location);

  /// Instant for a wall-clock time on the calendar date of [calendarDay].
  DateTime instantAt(LogDay calendarDay, int hour, int minute) => tz.TZDateTime(
    location,
    calendarDay.year,
    calendarDay.month,
    calendarDay.day,
    hour,
    minute,
  ).toUtc();

  /// An instant inside [day] carrying the wall-clock time of [now]; used when
  /// back-filling a past day so entries keep a sensible time of day.
  DateTime instantInDay(LogDay day, DateTime now) {
    final l = local(now);
    return instantForLogDay(day, l.hour, l.minute);
  }

  /// Instant of wall-clock [hour]:[minute] that belongs to log day [day].
  /// Times before the cutoff fall on the next calendar date.
  DateTime instantForLogDay(LogDay day, int hour, int minute) {
    final calendar = hour * 60 + minute < cutoffMinutes ? day.addDays(1) : day;
    return instantAt(calendar, hour, minute);
  }

  String timeLabel(DateTime instant) {
    final l = local(instant);
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
}
