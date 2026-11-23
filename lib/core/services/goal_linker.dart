/// Daily targets with two-way linkage between calories and macronutrient grams.
///
/// Energy factors: protein 4, fat 9, carbohydrate 4 kcal/g.
/// All values are kept at full double precision; the UI rounds only for
/// display, so repeated edits never accumulate rounding drift.
class MacroGoals {
  const MacroGoals({
    required this.calories,
    required this.protein,
    required this.fat,
    required this.carbs,
  });

  /// Builds goals from grams; calories follow from 4/9/4.
  factory MacroGoals.fromMacros({
    required double protein,
    required double fat,
    required double carbs,
  }) => MacroGoals(
    calories: energyOf(protein: protein, fat: fat, carbs: carbs),
    protein: protein,
    fat: fat,
    carbs: carbs,
  );

  static const kcalPerProtein = 4.0;
  static const kcalPerFat = 9.0;
  static const kcalPerCarbs = 4.0;

  /// Default 2000 kcal at 25% protein / 30% fat / 45% carbohydrate.
  static final standard = MacroGoals.fromMacros(
    protein: 125,
    fat: 2000 * 0.30 / 9,
    carbs: 225,
  );

  /// Energy share used when every macro is zero and a ratio is needed.
  static const _fallbackShare = (protein: 0.25, fat: 0.30, carbs: 0.45);

  final double calories;
  final double protein;
  final double fat;
  final double carbs;

  static double energyOf({
    required double protein,
    required double fat,
    required double carbs,
  }) => protein * kcalPerProtein + fat * kcalPerFat + carbs * kcalPerCarbs;

  double get macroEnergy => energyOf(protein: protein, fat: fat, carbs: carbs);

  /// User edited one macro: keep the others, recompute calories.
  MacroGoals withProtein(double grams) =>
      MacroGoals.fromMacros(protein: grams, fat: fat, carbs: carbs);
  MacroGoals withFat(double grams) =>
      MacroGoals.fromMacros(protein: protein, fat: grams, carbs: carbs);
  MacroGoals withCarbs(double grams) =>
      MacroGoals.fromMacros(protein: protein, fat: fat, carbs: grams);

  /// User edited calories: scale the three macros by their current energy
  /// ratio. The denominator is the energy the macros actually represent, so
  /// goals whose stored calories disagree with their grams are also handled.
  MacroGoals withCalories(double newCalories) {
    final energy = macroEnergy;
    if (energy <= 0) {
      return MacroGoals(
        calories: newCalories,
        protein: newCalories * _fallbackShare.protein / kcalPerProtein,
        fat: newCalories * _fallbackShare.fat / kcalPerFat,
        carbs: newCalories * _fallbackShare.carbs / kcalPerCarbs,
      );
    }
    final k = newCalories / energy;
    return MacroGoals(
      calories: newCalories,
      protein: protein * k,
      fat: fat * k,
      carbs: carbs * k,
    );
  }

  ({double protein, double fat, double carbs}) get energyShare {
    final e = macroEnergy;
    if (e <= 0) return (protein: 0, fat: 0, carbs: 0);
    return (
      protein: protein * kcalPerProtein / e,
      fat: fat * kcalPerFat / e,
      carbs: carbs * kcalPerCarbs / e,
    );
  }
}
