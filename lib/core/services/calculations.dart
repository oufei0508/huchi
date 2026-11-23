import '../models/records.dart';
import 'day_boundary.dart';
import 'goal_linker.dart';

/// Pure Dart calculation core shared by Windows, Android and (later) iOS.

// ---------------------------------------------------------------- nutrition

abstract final class NutritionCalc {
  static Nutrition total(Iterable<FoodEntry> entries) =>
      entries.fold(Nutrition.zero, (sum, e) => sum + e.nutrition);

  static Map<MealType, Nutrition> byMeal(Iterable<FoodEntry> entries) {
    final out = {for (final m in MealType.values) m: Nutrition.zero};
    for (final e in entries) {
      out[e.meal] = out[e.meal]! + e.nutrition;
    }
    return out;
  }

  static List<FoodEntry> onDay(
    Iterable<FoodEntry> entries,
    DayClock clock,
    LogDay day,
  ) {
    final start = clock.startOf(day), end = clock.endOf(day);
    return entries
        .where((e) => !e.eatenAt.isBefore(start) && e.eatenAt.isBefore(end))
        .toList()
      ..sort((a, b) => a.eatenAt.compareTo(b.eatenAt));
  }

  /// Nutrition of [amount] of a preset, proportional to its serving size.
  static Nutrition forAmount(FoodPreset preset, double amount) =>
      preset.nutrition.scale(amount / preset.servingAmount);

  /// Rescales an entry's nutrition when only its amount changes.
  static Nutrition rescale(Nutrition base, double baseAmount, double amount) =>
      baseAmount <= 0 ? base : base.scale(amount / baseAmount);

  static double energyFromMacros(double protein, double fat, double carbs) =>
      MacroGoals.energyOf(protein: protein, fat: fat, carbs: carbs);
}

/// Progress of one nutrient against its goal.
class GoalProgress {
  const GoalProgress(this.actual, this.goal);
  final double actual;
  final double goal;

  /// Completion ratio (may exceed 1); null when no goal is set.
  double? get ratio => goal > 0 ? actual / goal : null;
  double get remaining => goal > actual ? goal - actual : 0;
  double get over => actual > goal ? actual - goal : 0;
  bool get isOver => goal > 0 && actual > goal;
}

class DaySummary {
  DaySummary(this.total, this.byMeal, MacroGoals goals)
    : calories = GoalProgress(total.calories, goals.calories),
      protein = GoalProgress(total.protein, goals.protein),
      fat = GoalProgress(total.fat, goals.fat),
      carbs = GoalProgress(total.carbs, goals.carbs);

  factory DaySummary.of(Iterable<FoodEntry> dayEntries, MacroGoals goals) =>
      DaySummary(
        NutritionCalc.total(dayEntries),
        NutritionCalc.byMeal(dayEntries),
        goals,
      );

  final Nutrition total;
  final Map<MealType, Nutrition> byMeal;
  final GoalProgress calories;
  final GoalProgress protein;
  final GoalProgress fat;
  final GoalProgress carbs;
}

/// One day in a nutrition window; [nutrition] is null when nothing was logged
/// (a missing day is not a zero-calorie day).
class NutritionDay {
  const NutritionDay(this.day, this.nutrition, this.count);
  final LogDay day;
  final Nutrition? nutrition;
  final int count;
}

class NutritionWindow {
  NutritionWindow(this.days);

  factory NutritionWindow.build(
    Iterable<FoodEntry> entries,
    DayClock clock,
    LogDay endDay, {
    int length = 7,
  }) {
    final first = endDay.addDays(-(length - 1));
    final buckets = <LogDay, List<FoodEntry>>{};
    final start = clock.startOf(first), end = clock.endOf(endDay);
    for (final e in entries) {
      if (e.eatenAt.isBefore(start) || !e.eatenAt.isBefore(end)) continue;
      buckets.putIfAbsent(clock.dayOf(e.eatenAt), () => []).add(e);
    }
    return NutritionWindow([
      for (var i = 0; i < length; i++)
        () {
          final d = first.addDays(i);
          final list = buckets[d];
          return NutritionDay(
            d,
            list == null ? null : NutritionCalc.total(list),
            list?.length ?? 0,
          );
        }(),
    ]);
  }

  final List<NutritionDay> days;

  int get recordedDays => days.where((d) => d.nutrition != null).length;

  /// Mean over days that have records only; null when none.
  Nutrition? get recordedAverage {
    final n = recordedDays;
    if (n == 0) return null;
    final sum = days
        .where((d) => d.nutrition != null)
        .fold(Nutrition.zero, (s, d) => s + d.nutrition!);
    return sum.scale(1 / n);
  }
}

// --------------------------------------------------------------------- body

abstract final class BodyCalc {
  /// BMI = kg / (m²).
  static double? bmi(double? weightKg, double? heightCm) {
    if (weightKg == null || heightCm == null || heightCm <= 0) return null;
    final m = heightCm / 100;
    return weightKg / (m * m);
  }

  /// Fat mass = weight × measured body-fat %.
  static double? fatMass(double? weightKg, double? bodyFatPct) =>
      weightKg == null || bodyFatPct == null
      ? null
      : weightKg * bodyFatPct / 100;

  static double? leanMass(double? weightKg, double? bodyFatPct) {
    final fat = fatMass(weightKg, bodyFatPct);
    return fat == null ? null : weightKg! - fat;
  }

  /// Adult BMI bands published by Taiwan's Health Promotion Administration.
  static String bmiBand(double bmi) {
    if (bmi < 18.5) return '體重過輕';
    if (bmi < 24) return '健康體位';
    if (bmi < 27) return '過重';
    if (bmi < 30) return '輕度肥胖';
    if (bmi < 35) return '中度肥胖';
    return '重度肥胖';
  }
}

// -------------------------------------------------------------------- trend

class DayValue {
  const DayValue(this.day, this.value, this.samples);
  final LogDay day;
  final double value;
  final int samples;
}

class WindowAverage {
  const WindowAverage(this.length, this.average, this.measuredDays);
  final int length;

  /// Null when no day in the window has a measurement.
  final double? average;
  final int measuredDays;
}

class WeeklyComparison {
  const WeeklyComparison(this.current, this.previous);
  final WindowAverage current;
  final WindowAverage previous;

  /// Current 7-day average minus the preceding 7-day average.
  double? get delta => current.average == null || previous.average == null
      ? null
      : current.average! - previous.average!;
}

class LinearTrend {
  const LinearTrend(this.slopePerDay, this.intercept, this.points);
  final double slopePerDay;
  final double intercept;
  final int points;
  double get slopePerWeek => slopePerDay * 7;
}

abstract final class TrendCalc {
  /// Collapses several measurements on the same log day into their mean, so a
  /// day measured three times does not weigh three times in later averages.
  static List<DayValue> dailyMeans(
    Iterable<BodyMetric> metrics,
    DayClock clock,
    double? Function(BodyMetric) pick,
  ) {
    final sums = <LogDay, (double, int)>{};
    for (final m in metrics) {
      final v = pick(m);
      if (v == null) continue;
      final d = clock.dayOf(m.measuredAt);
      final (s, n) = sums[d] ?? (0.0, 0);
      sums[d] = (s + v, n + 1);
    }
    final days = sums.keys.toList()..sort();
    return [
      for (final d in days) DayValue(d, sums[d]!.$1 / sums[d]!.$2, sums[d]!.$2),
    ];
  }

  /// Mean of the daily means inside the [length]-day calendar window ending on
  /// [endDay] (inclusive). Missing days are skipped: never zero-filled and
  /// never carried forward.
  static WindowAverage windowAverage(
    List<DayValue> daily,
    LogDay endDay,
    int length,
  ) {
    final first = endDay.addDays(-(length - 1));
    var sum = 0.0, n = 0;
    for (final d in daily) {
      if (d.day >= first && d.day <= endDay) {
        sum += d.value;
        n++;
      }
    }
    return WindowAverage(length, n == 0 ? null : sum / n, n);
  }

  /// Compares the last 7 calendar days with the 7 days before them.
  static WeeklyComparison weekly(List<DayValue> daily, LogDay endDay) =>
      WeeklyComparison(
        windowAverage(daily, endDay, 7),
        windowAverage(daily, endDay.addDays(-7), 7),
      );

  /// Rolling [length]-day average evaluated on each measured day.
  static List<DayValue> rolling(List<DayValue> daily, int length) => [
    for (final d in daily)
      () {
        final w = windowAverage(daily, d.day, length);
        return DayValue(d.day, w.average!, w.measuredDays);
      }(),
  ];

  /// Least-squares line through the daily means of the window, using real
  /// day offsets as x so gaps between measurements are respected.
  static LinearTrend? linear(List<DayValue> daily, LogDay endDay, int length) {
    final first = endDay.addDays(-(length - 1));
    final pts = daily.where((d) => d.day >= first && d.day <= endDay).toList();
    if (pts.length < 2) return null;
    final xs = [for (final p in pts) p.day.difference(first).toDouble()];
    final n = pts.length;
    final mx = xs.reduce((a, b) => a + b) / n;
    final my = pts.fold(0.0, (s, p) => s + p.value) / n;
    var sxx = 0.0, sxy = 0.0;
    for (var i = 0; i < n; i++) {
      sxx += (xs[i] - mx) * (xs[i] - mx);
      sxy += (xs[i] - mx) * (pts[i].value - my);
    }
    if (sxx == 0) return null;
    final slope = sxy / sxx;
    return LinearTrend(slope, my - slope * mx, n);
  }

  static String describe(LinearTrend? t, {String unit = 'kg'}) {
    if (t == null) return '資料不足，至少需要兩天的量測';
    final w = t.slopePerWeek;
    if (w.abs() < 0.05) return '大致持平（每週 ${_signed(w)} $unit）';
    return '${w > 0 ? '上升' : '下降'}中（每週 ${_signed(w)} $unit）';
  }

  static String _signed(double v) =>
      '${v >= 0 ? '+' : '−'}${v.abs().toStringAsFixed(2)}';
}
