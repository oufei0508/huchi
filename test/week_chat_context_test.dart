import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/app/app_state.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/models/workout.dart';
import 'package:shiji/core/services/day_boundary.dart';
import 'package:shiji/core/services/week_report.dart';
import 'package:shiji/features/ai/ai_provider.dart';
import 'package:shiji/features/ai/chat_context.dart';

import 'support/helpers.dart';

void main() {
  // Tuesday 2026-12-22, 14:30 in Taipei.
  final now = DateTime.utc(2026, 12, 22, 6, 30);

  Future<void> eat(
    AppState s,
    LogDay day,
    String name,
    double kcal, {
    double protein = 10,
    int hour = 12,
    MealType meal = MealType.lunch,
    double? sodium,
    String note = '',
  }) => s.addEntry(
    s.newEntry(
      day: day,
      meal: meal,
      name: name,
      amount: 1,
      unit: '份',
      nutrition: Nutrition(calories: kcal, protein: protein, fat: 5, carbs: 20, sodium: sodium),
      note: note,
      eatenAt: s.clock.instantForLogDay(day, hour, 0),
    ),
  );

  test('weeks run Monday to Sunday, also across a year end', () {
    expect(WeekReport.startOf(LogDay(2026, 12, 22)), LogDay(2026, 12, 21));
    expect(WeekReport.startOf(LogDay(2026, 12, 21)), LogDay(2026, 12, 21));
    expect(WeekReport.startOf(LogDay(2026, 12, 27)), LogDay(2026, 12, 21));
    expect(WeekReport.startOf(LogDay(2027, 1, 1)), LogDay(2026, 12, 28));
  });

  test('the average skips empty days and, unless asked, the unfinished today', () async {
    final s = await openState(now: () => now);
    await eat(s, LogDay(2026, 12, 21), '便當', 1600, protein: 80);
    await eat(s, LogDay(2026, 12, 22), '豆漿', 200, protein: 20);
    // Last week: three recorded days, one with two entries.
    await eat(s, LogDay(2026, 12, 14), 'a', 1000);
    await eat(s, LogDay(2026, 12, 16), 'b', 1200);
    await eat(s, LogDay(2026, 12, 16), 'c', 300);
    await eat(s, LogDay(2026, 12, 20), 'd', 2000);
    // The Sunday before that belongs to another week.
    await eat(s, LogDay(2026, 12, 13), 'old', 9000);

    final w = s.week();
    expect((w.start, w.end, w.isCurrent), (LogDay(2026, 12, 21), LogDay(2026, 12, 27), true));
    expect(w.average!.calories, 1600);
    expect(w.countedDays, 1);
    expect(w.todayTotal!.calories, 200);
    expect(s.week(includeToday: true).average!.calories, 900);

    final last = s.week(weeksAgo: 1);
    expect(last.countedDays, 3);
    expect(last.average!.calories, 1500, reason: '(1000 + 1500 + 2000) / 3');
    expect(last.todayTotal, isNull);
    expect(s.week(weeksAgo: 5).average, isNull);
    expect(s.firstRecordDay, LogDay(2026, 12, 13));
  });

  test('the 7-day window for AI trends ends yesterday', () async {
    final s = await openState(now: () => now);
    await eat(s, LogDay(2026, 12, 22), '今天才吃一口', 100);
    await eat(s, LogDay(2026, 12, 21), 'a', 2000);
    await eat(s, LogDay(2026, 12, 15), 'b', 1000);
    await eat(s, LogDay(2026, 12, 14), 'too old', 9000);
    expect(s.nutritionWindow().recordedAverage!.calories, 1500);
  });

  test('weight and exercise of the week', () async {
    final s = await openState(now: () => now);
    for (final (d, kg) in [(20, 70.0), (21, 63.0), (22, 62.0)]) {
      await s.addMetric(measuredAt: s.clock.instantForLogDay(LogDay(2026, 12, d), 8, 0), weightKg: kg);
    }
    await s.addWorkouts([
      s.newWorkout(day: LogDay(2026, 12, 21), kind: WorkoutKind.cardio, name: '跑步機', durationMin: 30, calories: 300,
          doneAt: s.clock.instantForLogDay(LogDay(2026, 12, 21), 19, 0)),
      s.newWorkout(day: LogDay(2026, 12, 20), kind: WorkoutKind.cardio, name: '飛輪', durationMin: 60, calories: 900,
          doneAt: s.clock.instantForLogDay(LogDay(2026, 12, 20), 19, 0)),
    ]);
    final w = s.week();
    expect((w.weight.average, w.weight.measuredDays), (62.5, 2));
    expect((w.workouts.length, w.workoutMinutes, w.burned), (1, 30.0, 300.0));
  });

  test('the chat gets every food of today, yesterday, daily totals and averages', () async {
    final s = await openState(now: () => now);
    await eat(s, LogDay(2026, 12, 22), '無糖豆漿', 132, protein: 13.6, hour: 8, meal: MealType.breakfast);
    await eat(s, LogDay(2026, 12, 22), '雞腿\n便當', 820, protein: 35, sodium: 900, note: '飯少');
    await eat(s, LogDay(2026, 12, 21), '滷味', 1500, hour: 19, meal: MealType.dinner);
    await s.addWorkouts([s.newWorkout(day: s.today, kind: WorkoutKind.strength, name: '深蹲', sets: 4, reps: 12, weightKg: 40)]);
    await s.addMetric(measuredAt: now, weightKg: 61.23, bodyFatPct: 24.4);

    final c = ChatContext.build(s);
    expect(c, contains('現在：2026/12/22（二） 14:30'));
    expect(c, contains('熱量 已吃 952 kcal'));
    expect(c, contains('・早餐 08:00 無糖豆漿 1 份：132 kcal，蛋白質 13.6 g'));
    expect(c, contains('・午餐 12:00 雞腿 便當 1 份：820 kcal'), reason: 'one line per food');
    expect(c, contains('（飯少）'));
    expect(c, contains('鈉 900 mg'));
    expect(c, contains('昨天吃的：晚餐 滷味 1500 kcal'));
    expect(c, contains('12/20 無紀錄、12/21 1500 kcal／10 g'));
    expect(c, isNot(contains('12/22 952')), reason: 'today is not listed as a finished day');
    expect(c, contains('本週平均（12/21–12/27，不含今天）：1500 kcal'));
    expect(c, contains('上週平均（12/14–12/20）：沒有足夠紀錄'));
    expect(c, contains('深蹲（4 組 × 12 下 · 40 kg）'));
    expect(c, isNot(contains('61.2')), reason: 'weight is not sent');
    expect(c, isNot(contains('24.4')), reason: 'body fat is not sent');

    final prompt = AiPrompts.chatPrompt(today: c, turns: const [ChatTurn(fromUser: true, text: '我今天吃了什麼')]);
    expect(prompt, contains('你看得到'));
    expect(prompt.indexOf('無糖豆漿'), lessThan(prompt.indexOf('我今天吃了什麼')));
  });

  test('an empty app and a very long day both stay short and honest', () async {
    final s = await openState(now: () => now);
    expect(ChatContext.build(s), allOf(contains('今天吃的：還沒有紀錄'), contains('昨天吃的：沒有紀錄')));
    for (var i = 0; i < 40; i++) {
      await eat(s, s.today, '很長的名字' * 12, 10);
    }
    final c = ChatContext.build(s);
    expect(c, contains('其餘 10 筆略'));
    expect(c, contains('熱量 已吃 400 kcal'), reason: 'the total still has all of them');
    expect(c.length, lessThan(5000));
  });
}
