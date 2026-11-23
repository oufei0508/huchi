/// Immutable nutrition totals. Optional micronutrients stay null when unknown so
/// that "not recorded" is never confused with zero.
class Nutrition {
  const Nutrition({
    this.calories = 0,
    this.protein = 0,
    this.fat = 0,
    this.carbs = 0,
    this.fiber,
    this.sugar,
    this.sodium,
  });

  final double calories;
  final double protein;
  final double fat;
  final double carbs;
  final double? fiber;
  final double? sugar;
  final double? sodium;

  static const zero = Nutrition();

  Nutrition operator +(Nutrition o) => Nutrition(
    calories: calories + o.calories,
    protein: protein + o.protein,
    fat: fat + o.fat,
    carbs: carbs + o.carbs,
    fiber: _addOpt(fiber, o.fiber),
    sugar: _addOpt(sugar, o.sugar),
    sodium: _addOpt(sodium, o.sodium),
  );

  Nutrition scale(double factor) => Nutrition(
    calories: calories * factor,
    protein: protein * factor,
    fat: fat * factor,
    carbs: carbs * factor,
    fiber: fiber == null ? null : fiber! * factor,
    sugar: sugar == null ? null : sugar! * factor,
    sodium: sodium == null ? null : sodium! * factor,
  );

  static double? _addOpt(double? a, double? b) =>
      a == null && b == null ? null : (a ?? 0) + (b ?? 0);
}

enum MealType {
  breakfast('breakfast', '早餐'),
  lunch('lunch', '午餐'),
  dinner('dinner', '晚餐'),
  snack('snack', '點心');

  const MealType(this.code, this.label);
  final String code;
  final String label;

  static MealType parse(Object? code) => values.firstWhere(
    (m) => m.code == code,
    orElse: () => throw FormatException('未知的餐別：$code'),
  );

  /// Reasonable default for quick entry based on local wall-clock hour.
  static MealType forHour(int hour) {
    if (hour >= 4 && hour < 10) return breakfast;
    if (hour >= 10 && hour < 15) return lunch;
    if (hour >= 17 && hour < 21) return dinner;
    return snack;
  }
}
