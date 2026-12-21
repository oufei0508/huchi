import '../models/records.dart';
import '../models/workout.dart';
import 'calculations.dart';
import 'day_boundary.dart';

/// One calendar week (Monday–Sunday) of intake, weight and exercise.
///
/// Averages use days that have records only. Today is left out while it is
/// still running (half a day would drag the average down) unless
/// [includeToday] is set.
class WeekReport {
  WeekReport._({
    required this.window,
    required this.today,
    required this.includeToday,
    required this.weight,
    required this.workouts,
  });

  factory WeekReport.build({
    required Iterable<FoodEntry> entries,
    required Iterable<Workout> workouts,
    required List<DayValue> weightDaily,
    required DayClock clock,
    required LogDay today,
    required LogDay anyDay,
    bool includeToday = false,
  }) {
    final start = startOf(anyDay), end = start.addDays(6);
    final from = clock.startOf(start), to = clock.endOf(end);
    final kg = [
      for (final d in weightDaily)
        if (d.day >= start && d.day <= end) d.value,
    ];
    return WeekReport._(
      window: NutritionWindow.build(entries, clock, end),
      today: today,
      includeToday: includeToday,
      weight: WindowAverage(
        7,
        kg.isEmpty ? null : kg.reduce((a, b) => a + b) / kg.length,
        kg.length,
      ),
      workouts: [
        for (final w in workouts)
          if (!w.doneAt.isBefore(from) && w.doneAt.isBefore(to)) w,
      ],
    );
  }

  /// Monday of the week [d] belongs to.
  static LogDay startOf(LogDay d) => d.addDays(1 - d.weekday);

  final NutritionWindow window;
  final LogDay today;
  final bool includeToday;
  final WindowAverage weight;
  final List<Workout> workouts;

  LogDay get start => window.days.first.day;
  LogDay get end => window.days.last.day;
  bool get isCurrent => start <= today && today <= end;

  /// Whether [d] is part of the average.
  bool counts(NutritionDay d) =>
      d.nutrition != null && (d.day < today || (includeToday && d.day == today));

  int get countedDays => window.days.where(counts).length;

  /// Today's running total when this is the current week and it has records.
  Nutrition? get todayTotal =>
      window.days.where((d) => d.day == today).firstOrNull?.nutrition;

  Nutrition? get average {
    final list = window.days.where(counts).toList();
    if (list.isEmpty) return null;
    return list.fold(Nutrition.zero, (s, d) => s + d.nutrition!).scale(1 / list.length);
  }

  double get burned => workouts.fold(0, (s, w) => s + (w.calories ?? 0));
  double get workoutMinutes => workouts.fold(
    0,
    (s, w) => s + (WorkoutCalc.minutes(w.kind, w.durationMin, w.sets) ?? 0),
  );
}
