import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/services/calculations.dart';
import 'package:shiji/core/services/day_boundary.dart';
import 'package:shiji/core/services/device_zone.dart';
import 'package:shiji/core/services/goal_linker.dart';

import 'support/helpers.dart';

void main() {
  final taipei = DayClock.of('Asia/Taipei', 0);

  group('daily boundary', () {
    test('midnight boundary follows the IANA zone, not UTC', () {
      // 2026-10-05 16:30 UTC = 2026-10-06 00:30 Taipei
      expect(taipei.dayOf(DateTime.utc(2026, 10, 5, 16, 30)), LogDay(2026, 10, 6));
      expect(taipei.dayOf(DateTime.utc(2026, 10, 5, 15, 59)), LogDay(2026, 10, 5));
    });

    test('04:00 cutoff keeps a late-night snack on the previous day', () {
      final c = DayClock.of('Asia/Taipei', 4 * 60);
      // 02:30 Taipei on the 6th belongs to the 5th
      expect(c.dayOf(DateTime.utc(2026, 10, 5, 18, 30)), LogDay(2026, 10, 5));
      // 04:00 exactly starts the 6th
      expect(c.dayOf(DateTime.utc(2026, 10, 5, 20, 0)), LogDay(2026, 10, 6));
      expect(c.startOf(LogDay(2026, 10, 6)), DateTime.utc(2026, 10, 5, 20));
      expect(c.endOf(LogDay(2026, 10, 6)), DateTime.utc(2026, 10, 6, 20));
    });

    test('instantForLogDay round-trips through dayOf on both sides of cutoff', () {
      final c = DayClock.of('Asia/Taipei', 4 * 60);
      final day = LogDay(2026, 10, 6);
      for (final (h, m) in [(4, 0), (12, 30), (23, 59), (0, 10), (3, 59)]) {
        expect(c.dayOf(c.instantForLogDay(day, h, m)), day, reason: '$h:$m');
      }
    });

    test('DST days are 23 or 25 hours, never forced to 24', () {
      final ny = DayClock.of('America/New_York', 0);
      final spring = LogDay(2026, 3, 8), fall = LogDay(2026, 11, 1);
      expect(ny.endOf(spring).difference(ny.startOf(spring)).inHours, 23);
      expect(ny.endOf(fall).difference(ny.startOf(fall)).inHours, 25);
      expect(
        ny.endOf(LogDay(2026, 6, 1)).difference(ny.startOf(LogDay(2026, 6, 1))).inHours,
        24,
      );
    });

    test('LogDay arithmetic crosses months and years', () {
      expect(LogDay(2026, 12, 31).addDays(1), LogDay(2027, 1, 1));
      expect(LogDay(2026, 3, 1).addDays(-1), LogDay(2026, 2, 28));
      expect(LogDay(2026, 10, 6).difference(LogDay(2026, 9, 29)), 7);
      expect(LogDay.parse('2026-10-06').key, '2026-10-06');
    });

    test('unknown zone is rejected; device guess is a real zone', () {
      expect(DayClock.isValidZone('Mars/Olympus'), isFalse);
      expect(DayClock.isValidZone(guessDeviceTimeZone()), isTrue);
    });
  });

  group('weight averages', () {
    DateTime at(int day, [int hour = 0]) => DateTime.utc(2026, 10, day, hour);

    test('several weigh-ins on one day are averaged first', () {
      final daily = TrendCalc.dailyMeans(
        [weight(at(1, 0), 70), weight(at(1, 5), 72), weight(at(2, 1), 68)],
        taipei,
        (m) => m.weightKg,
      );
      expect(daily.map((d) => d.value), [71, 68]);
      expect(daily.first.samples, 2);
      // 7-day mean is (71 + 68) / 2, not (70 + 72 + 68) / 3
      expect(TrendCalc.windowAverage(daily, LogDay(2026, 10, 2), 7).average, 69.5);
    });

    test('missing days are skipped, not zero-filled or carried forward', () {
      final daily = TrendCalc.dailyMeans(
        [weight(at(1, 1), 70), weight(at(6, 1), 72)],
        taipei,
        (m) => m.weightKg,
      );
      final w = TrendCalc.windowAverage(daily, LogDay(2026, 10, 7), 7);
      expect(w.average, 71);
      expect(w.measuredDays, 2);
      final empty = TrendCalc.windowAverage(daily, LogDay(2026, 9, 20), 7);
      expect(empty.average, isNull);
      expect(empty.measuredDays, 0);
    });

    test('7 / 14 / 30 day windows use calendar days ending today', () {
      final daily = [
        DayValue(LogDay(2026, 9, 8), 80, 1), // 29 days before Oct 7
        DayValue(LogDay(2026, 9, 25), 76, 1), // 12 days before
        DayValue(LogDay(2026, 10, 5), 72, 1),
      ];
      final end = LogDay(2026, 10, 7);
      expect(TrendCalc.windowAverage(daily, end, 7).average, 72);
      expect(TrendCalc.windowAverage(daily, end, 14).average, 74);
      expect(TrendCalc.windowAverage(daily, end, 30).average, 76);
      // Oct 7 minus 29 days is Sep 8: still inside; Sep 7 would not be.
      expect(
        TrendCalc.windowAverage([DayValue(LogDay(2026, 9, 7), 99, 1)], end, 30).average,
        isNull,
      );
    });

    test('weekly comparison is last 7 days minus the 7 before', () {
      final daily = [
        DayValue(LogDay(2026, 9, 25), 71, 1),
        DayValue(LogDay(2026, 9, 28), 71.4, 1),
        DayValue(LogDay(2026, 10, 3), 70.2, 1),
        DayValue(LogDay(2026, 10, 6), 70.0, 1),
      ];
      final w = TrendCalc.weekly(daily, LogDay(2026, 10, 7));
      expect(w.current.average, closeTo(70.1, 1e-9));
      expect(w.previous.average, closeTo(71.2, 1e-9));
      expect(w.delta, closeTo(-1.1, 1e-9));
      expect(TrendCalc.weekly(daily.sublist(2), LogDay(2026, 10, 7)).delta, isNull);
    });

    test('linear trend uses real day gaps as x', () {
      // 0.1 kg/day on days 0, 1 and 10 → exact line despite the gap
      final daily = [
        DayValue(LogDay(2026, 9, 8), 70, 1),
        DayValue(LogDay(2026, 9, 9), 70.1, 1),
        DayValue(LogDay(2026, 9, 18), 71, 1),
      ];
      final t = TrendCalc.linear(daily, LogDay(2026, 10, 7), 30)!;
      expect(t.slopePerDay, closeTo(0.1, 1e-9));
      expect(t.slopePerWeek, closeTo(0.7, 1e-9));
      expect(TrendCalc.linear(daily.sublist(0, 1), LogDay(2026, 10, 7), 30), isNull);
      expect(TrendCalc.describe(t), contains('上升'));
      expect(TrendCalc.describe(null), contains('資料不足'));
    });

    test('rolling average is evaluated on each measured day', () {
      final daily = [
        DayValue(LogDay(2026, 10, 1), 70, 1),
        DayValue(LogDay(2026, 10, 2), 72, 1),
        DayValue(LogDay(2026, 10, 12), 80, 1),
      ];
      expect(TrendCalc.rolling(daily, 7).map((d) => d.value), [70, 71, 80]);
    });
  });

  group('body', () {
    test('BMI and fat mass formulas', () {
      expect(BodyCalc.bmi(70, 175), closeTo(22.857, 0.001));
      expect(BodyCalc.bmi(70, null), isNull);
      expect(BodyCalc.bmi(null, 175), isNull);
      expect(BodyCalc.fatMass(70, 20), 14);
      expect(BodyCalc.leanMass(70, 20), 56);
      expect(BodyCalc.fatMass(70, null), isNull);
      expect(BodyCalc.bmiBand(18.4), '體重過輕');
      expect(BodyCalc.bmiBand(22), '健康體位');
      expect(BodyCalc.bmiBand(24), '過重');
      expect(BodyCalc.bmiBand(27), '輕度肥胖');
    });
  });

  group('nutrition', () {
    final goals = MacroGoals.fromMacros(protein: 100, fat: 50, carbs: 200);
    DateTime tp(int day, int hour) => taipei.instantAt(LogDay(2026, 10, day), hour, 0);

    test('daily totals, per-meal totals and progress', () {
      final entries = [
        food(tp(6, 8), '蛋餅', 300, meal: MealType.breakfast, p: 12, f: 14, c: 30),
        food(tp(6, 12), '便當', 800, p: 35, f: 30, c: 95),
        food(tp(6, 19), '沙拉', 250, meal: MealType.dinner, p: 20, f: 10, c: 15),
        food(tp(5, 12), '昨天', 999),
      ];
      final day = NutritionCalc.onDay(entries, taipei, LogDay(2026, 10, 6));
      expect(day.map((e) => e.name), ['蛋餅', '便當', '沙拉']);
      final s = DaySummary.of(day, goals);
      expect(s.total.calories, 1350);
      expect(s.total.protein, 67);
      expect(s.byMeal[MealType.lunch]!.calories, 800);
      expect(s.byMeal[MealType.snack]!.calories, 0);
      expect(goals.calories, 1650);
      expect(s.calories.ratio, closeTo(1350 / 1650, 1e-12));
      expect(s.calories.remaining, 300);
      expect(s.calories.over, 0);
      expect(s.calories.isOver, isFalse);
    });

    test('over-goal and no-goal progress', () {
      const over = GoalProgress(120, 100);
      expect(over.isOver, isTrue);
      expect(over.over, 20);
      expect(over.remaining, 0);
      const none = GoalProgress(50, 0);
      expect(none.ratio, isNull);
      expect(none.isOver, isFalse);
    });

    test('changing the amount rescales nutrition proportionally', () {
      final preset = FoodPreset(
        id: 'x',
        meta: meta(),
        name: '雞胸肉',
        servingAmount: 100,
        servingUnit: 'g',
        nutrition: const Nutrition(
          calories: 165, protein: 31, fat: 3.6, carbs: 0, sodium: 74,
        ),
      );
      final n = NutritionCalc.forAmount(preset, 150);
      expect(n.calories, closeTo(247.5, 1e-9));
      expect(n.protein, closeTo(46.5, 1e-9));
      expect(n.fat, closeTo(5.4, 1e-9));
      expect(n.sodium, closeTo(111, 1e-9));
      expect(n.fiber, isNull, reason: 'unknown stays unknown');
      // Scaling there and back does not drift.
      final back = NutritionCalc.rescale(n, 150, 100);
      expect(back.calories, closeTo(165, 1e-9));
    });

    test('7-day window: recorded-day average ignores days without records', () {
      final entries = [
        food(tp(6, 12), 'a', 2000, p: 100),
        food(tp(4, 12), 'b', 1000, p: 40),
        food(tp(4, 19), 'c', 500, p: 20),
        food(tp(2, 12), 'zero', 0, p: 0, f: 0, c: 0), // a real 0-kcal record
        food(tp(1, 12), 'd', 100),
        // Sep 29 is outside the 7-day window ending Oct 6
        food(taipei.instantAt(LogDay(2026, 9, 29), 12, 0), 'old', 9999),
      ];
      final w = NutritionWindow.build(entries, taipei, LogDay(2026, 10, 6));
      expect(w.days.length, 7);
      expect(w.days.first.day, LogDay(2026, 9, 30));
      expect(w.recordedDays, 4);
      expect(w.days[5].nutrition, isNull, reason: 'Oct 5 has no records');
      expect(w.days[2].nutrition!.calories, 0, reason: 'zero-calorie day counts');
      // (2000 + 1500 + 0 + 100) / 4 recorded days
      expect(w.recordedAverage!.calories, 900);
      expect(w.recordedAverage!.protein, closeTo((100 + 60 + 0 + 10) / 4, 1e-9));
      expect(NutritionWindow.build([], taipei, LogDay(2026, 10, 6)).recordedAverage, isNull);
    });
  });
}
