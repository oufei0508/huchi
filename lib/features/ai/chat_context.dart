import '../../app/app_state.dart';
import '../../core/models/records.dart';
import '../../core/services/calculations.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/validation.dart';
import '../../core/services/week_report.dart';

/// The user's own records as text for the 「問小狐狸」 chat: what was eaten
/// today and yesterday, totals against the goals, the last days and the
/// weekly averages, and exercise. Weight and body fat are not included.
abstract final class ChatContext {
  static const maxToday = 30;
  static const maxYesterday = 15;

  static String build(AppState s) {
    final today = s.today;
    final now = s.clock.local(s.now());
    final sum = s.summaryOn(today);
    final entries = s.entriesOn(today);
    final yesterday = s.entriesOn(today.addDays(-1));
    final moves = s.workoutsOn(today);
    final burned = s.burnedOn(today);
    final hh = now.hour.toString().padLeft(2, '0'), mm = now.minute.toString().padLeft(2, '0');

    return [
      '現在：${today.year}/${today.label} $hh:$mm',
      '今日合計：${[
        _part('熱量', sum.calories, ' kcal'),
        _part('蛋白質', sum.protein, ' g'),
        _part('脂肪', sum.fat, ' g'),
        _part('碳水', sum.carbs, ' g'),
        ..._micro(sum.total),
      ].join('；')}',
      if (entries.isEmpty)
        '今天吃的：還沒有紀錄'
      else ...[
        '今天吃的（共 ${entries.length} 筆）：',
        for (final e in entries.take(maxToday)) '・${_entry(e, s.clock)}',
        if (entries.length > maxToday) '・其餘 ${entries.length - maxToday} 筆略（已算進合計）',
      ],
      if (moves.isNotEmpty)
        '今天運動：${moves.take(10).map((w) => w.detail.isEmpty ? w.name : '${w.name}（${w.detail}）').join('、')}'
            '${burned > 0 ? '，約消耗 ${fmt(burned, digits: 0)} kcal（不含在目標內）' : ''}',
      if (yesterday.isEmpty)
        '昨天吃的：沒有紀錄'
      else
        '昨天吃的：${yesterday.take(maxYesterday).map((e) => '${e.meal.label} ${_name(e)} ${fmt(e.nutrition.calories, digits: 0)} kcal').join('、')}'
            '${yesterday.length > maxYesterday ? '等 ${yesterday.length} 筆' : ''}',
      '前 7 天每日（熱量／蛋白質）：${NutritionWindow.build(s.entries, s.clock, today.addDays(-1)).days.map(_day).join('、')}',
      _week('本週', '，不含今天', s.week()),
      _week('上週', '', s.week(weeksAgo: 1)),
    ].join('\n');
  }

  static String _part(String name, GoalProgress p, String unit) {
    final eaten = '$name 已吃 ${fmt(p.actual, digits: 0)}$unit';
    if (p.goal <= 0) return '$eaten（沒有設定目標）';
    final left = p.goal - p.actual;
    return '$eaten／目標 ${fmt(p.goal, digits: 0)}$unit'
        '（${left >= 0 ? '還剩 ${fmt(left, digits: 0)}' : '超過 ${fmt(-left, digits: 0)}'}$unit）';
  }

  /// Optional nutrients, only when some entry has them.
  static List<String> _micro(Nutrition n) => [
    if (n.fiber != null) '纖維 ${fmt(n.fiber)} g（只含有填的項目）',
    if (n.sugar != null) '糖 ${fmt(n.sugar)} g（只含有填的項目）',
    if (n.sodium != null) '鈉 ${fmt(n.sodium, digits: 0)} mg（只含有填的項目）',
  ];

  static String _oneLine(String s, int max) {
    final v = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return v.length > max ? '${v.substring(0, max)}…' : v;
  }

  static String _name(FoodEntry e) => _oneLine(e.name, 40);

  static String _entry(FoodEntry e, DayClock clock) {
    final n = e.nutrition;
    return '${e.meal.label} ${clock.timeLabel(e.eatenAt)} ${_name(e)} ${fmt(e.amount)} ${e.unit}：'
        '${fmt(n.calories, digits: 0)} kcal，蛋白質 ${fmt(n.protein)} g、脂肪 ${fmt(n.fat)} g、碳水 ${fmt(n.carbs)} g'
        '${e.note.trim().isEmpty ? '' : '（${_oneLine(e.note, 40)}）'}';
  }

  static String _day(NutritionDay d) => d.nutrition == null
      ? '${d.day.shortLabel} 無紀錄'
      : '${d.day.shortLabel} ${fmt(d.nutrition!.calories, digits: 0)} kcal／${fmt(d.nutrition!.protein, digits: 0)} g';

  static String _week(String name, String extra, WeekReport w) {
    final label = '$name平均（${w.start.shortLabel}–${w.end.shortLabel}$extra）';
    final a = w.average;
    if (a == null) return '$label：沒有足夠紀錄';
    return '$label：${fmt(a.calories, digits: 0)} kcal、蛋白質 ${fmt(a.protein)} g、'
        '脂肪 ${fmt(a.fat)} g、碳水 ${fmt(a.carbs)} g（${w.countedDays} 天有紀錄）';
  }
}
