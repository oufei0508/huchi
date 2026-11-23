enum ReminderKind {
  breakfast('breakfast', '早餐', 8 * 60, '{user}，早餐吃了嗎？吃了記得記下來喔。'),
  lunch('lunch', '午餐', 12 * 60 + 30, '{user}，午餐記了沒？順手記一下吧。'),
  dinner('dinner', '晚餐', 19 * 60, '{user}，晚餐吃了什麼？跟{self}說說吧。'),
  weigh('weigh', '量體重', 7 * 60 + 30, '{user}，早上空腹量一下體重吧。');

  const ReminderKind(this.code, this.label, this.defaultMinutes, this.message);
  final String code;
  final String label;
  final int defaultMinutes;

  /// Notification text; {user} / {self} come from the AI persona.
  final String message;

  /// Stable notification id.
  int get id => 101 + index;

  String get key => 'reminder_$code';
}

/// Daily reminders: minutes after midnight per kind, null = off.
class Reminders {
  const Reminders([this.times = const {}]);

  final Map<ReminderKind, int> times;

  bool isOn(ReminderKind k) => times.containsKey(k);
  int minutesOf(ReminderKind k) => times[k] ?? k.defaultMinutes;

  Reminders set(ReminderKind k, int? minutes) {
    final next = Map<ReminderKind, int>.of(times);
    if (minutes == null) {
      next.remove(k);
    } else {
      next[k] = minutes;
    }
    return Reminders(next);
  }

  static String format(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  Map<String, String> toMap() => {
    for (final k in ReminderKind.values) k.key: isOn(k) ? format(times[k]!) : '',
  };

  /// Missing keys keep [fallback]; '' = off; bad values throw.
  factory Reminders.fromMap(Map<String, String> m, Reminders fallback) {
    final out = Map<ReminderKind, int>.of(fallback.times);
    for (final k in ReminderKind.values) {
      final v = m[k.key];
      if (v == null) continue;
      if (v.isEmpty) {
        out.remove(k);
        continue;
      }
      final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(v);
      final h = match == null ? null : int.parse(match.group(1)!);
      final mi = match == null ? null : int.parse(match.group(2)!);
      if (h == null || mi == null || h > 23 || mi > 59) {
        throw FormatException('settings.${k.key} 無效');
      }
      out[k] = h * 60 + mi;
    }
    return Reminders(out);
  }

  @override
  bool operator ==(Object other) =>
      other is Reminders &&
      other.times.length == times.length &&
      times.entries.every((e) => other.times[e.key] == e.value);

  @override
  int get hashCode => Object.hashAll([for (final k in ReminderKind.values) times[k]]);
}
