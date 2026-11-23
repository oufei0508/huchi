import '../models/body_profile.dart';
import 'day_boundary.dart';

/// The plan towards the weight goal.
class GoalPlan {
  const GoalPlan({
    required this.changeKg,
    required this.days,
    required this.dailyKcal,
    required this.weeklyKg,
    required this.warning,
  });

  /// Target minus current weight (negative = lose).
  final double changeKg;
  final int days;

  /// Suggested daily intake (TDEE plus the daily surplus / deficit).
  final double dailyKcal;
  final double weeklyKg;

  /// Plain-language reason the pace is not advisable, or null.
  final String? warning;
}

/// Energy estimates. These are population formulas, shown as estimates.
abstract final class EnergyCalc {
  /// Energy in one kilogram of body weight change (common approximation).
  static const kcalPerKg = 7700.0;

  /// Age in whole years from the birth year (may be one year high before the
  /// birthday; only the year is stored).
  static int? age(int? birthYear, LogDay today) =>
      birthYear == null || birthYear > today.year ? null : today.year - birthYear;

  /// Basal metabolic rate, Mifflin–St Jeor (kcal/day).
  static double? bmr({
    required Sex sex,
    required int? age,
    required double? heightCm,
    required double? weightKg,
  }) {
    if (sex == Sex.unset || age == null || heightCm == null || weightKg == null) return null;
    final base = 10 * weightKg + 6.25 * heightCm - 5 * age;
    return sex == Sex.male ? base + 5 : base - 161;
  }

  /// Total daily energy expenditure.
  static double? tdee(double? bmr, ActivityLevel activity) =>
      bmr == null ? null : bmr * activity.factor;

  /// Daily intake that reaches [targetKg] by [targetDate]; null when any
  /// input is missing or the date is not in the future.
  static GoalPlan? plan({
    required double? currentKg,
    required double? targetKg,
    required LogDay? targetDate,
    required LogDay today,
    required double? tdee,
    required double? bmr,
  }) {
    if (currentKg == null || targetKg == null || targetDate == null || tdee == null) return null;
    final days = targetDate.difference(today);
    if (days <= 0) return null;
    final change = targetKg - currentKg;
    final dailyKcal = tdee + change * kcalPerKg / days;
    final weekly = change / days * 7;
    String? warning;
    if (change < 0 && -weekly > currentKg * 0.01) {
      warning = '這個速度每週要減 ${(-weekly).toStringAsFixed(2)} kg，超過體重的 1%，建議把目標日期往後延。';
    } else if (change < 0 && bmr != null && dailyKcal < bmr) {
      warning = '建議攝取低於基礎代謝，不建議長期這樣吃，請把目標日期往後延。';
    } else if (change > 0 && weekly > 0.5) {
      warning = '這個速度每週要增加 ${weekly.toStringAsFixed(2)} kg，偏快，建議把目標日期往後延。';
    }
    return GoalPlan(
      changeKg: change,
      days: days,
      dailyKcal: dailyKcal,
      weeklyKg: weekly,
      warning: warning,
    );
  }
}
