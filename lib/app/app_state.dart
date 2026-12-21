
import 'package:flutter/foundation.dart';

import '../core/models/app_settings.dart';
import '../core/models/meal_combo.dart';
import '../core/models/records.dart';
import '../core/models/workout.dart';
import '../core/repositories/repositories.dart';
import '../core/repositories/sqlite_store.dart';
import '../core/services/backup_service.dart';
import '../core/services/calculations.dart';
import '../core/services/day_boundary.dart';
import '../core/services/week_report.dart';
import '../features/cloud/recovery_store.dart';

/// Body numbers shown on the dashboard and the trends page.
class BodySnapshot {
  BodySnapshot({
    required this.weightDaily,
    required this.fatDaily,
    required this.today,
    required this.heightCm,
  });

  final List<DayValue> weightDaily;
  final List<DayValue> fatDaily;
  final LogDay today;
  final double? heightCm;

  static DayValue? _on(List<DayValue> list, LogDay day) {
    for (final d in list.reversed) {
      if (d.day == day) return d;
      if (d.day < day) break;
    }
    return null;
  }

  DayValue? get todayWeight => _on(weightDaily, today);
  DayValue? get latestWeight => weightDaily.isEmpty ? null : weightDaily.last;
  DayValue? get latestFat => fatDaily.isEmpty ? null : fatDaily.last;

  WindowAverage weightAvg(int days) =>
      TrendCalc.windowAverage(weightDaily, today, days);
  WindowAverage fatAvg(int days) =>
      TrendCalc.windowAverage(fatDaily, today, days);
  WeeklyComparison get weeklyWeight => TrendCalc.weekly(weightDaily, today);
  WeeklyComparison get weeklyFat => TrendCalc.weekly(fatDaily, today);
  LinearTrend? weightTrend(int days) =>
      TrendCalc.linear(weightDaily, today, days);

  double? get bmi => BodyCalc.bmi(latestWeight?.value, heightCm);
  double? get fatMass => BodyCalc.fatMass(latestWeight?.value, latestFat?.value);
}

/// Application state: an in-memory view of the local database plus every
/// write operation the UI can trigger. All reads work offline.
class AppState extends ChangeNotifier {
  AppState({
    required this.store,
    required this.recovery,
    required String deviceTimeZone,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now,
       _settings = AppSettings.defaults(deviceTimeZone),
       backup = BackupService(store, clock: now);

  final DataStore store;
  final RecoveryStore recovery;
  final DateTime Function() now;
  final BackupService backup;

  AppSettings _settings;
  late DayClock _clock = DayClock.of(_settings.timeZone, _settings.dayCutoffMinutes);
  late Profile _profile;
  List<FoodEntry> _entries = const [];
  List<BodyMetric> _metrics = const [];
  List<FoodPreset> _presets = const [];
  List<AiAnalysis> _analyses = const [];
  List<Workout> _workouts = const [];
  List<WorkoutPlan> _plans = const [];
  List<MealCombo> _combos = const [];

  AppSettings get settings => _settings;
  DayClock get clock => _clock;
  Profile get profile => _profile;
  List<FoodEntry> get entries => _entries;
  List<BodyMetric> get metrics => _metrics;

  /// Sorted by usageCount desc, then lastUsedAt desc.
  List<FoodPreset> get presets => _presets;
  List<AiAnalysis> get analyses => _analyses;

  /// Oldest first.
  List<Workout> get workouts => _workouts;

  /// Most recently changed first.
  List<WorkoutPlan> get plans => _plans;

  /// Meals eaten often; most recently used first.
  List<MealCombo> get combos => _combos;

  LogDay get today => _clock.dayOf(now());

  Future<void> load() async {
    final fallback = AppSettings.defaults(
      DayClock.isValidZone(_settings.timeZone) ? _settings.timeZone : 'UTC',
    );
    var s = await store.settings.load(fallback);
    if (!DayClock.isValidZone(s.timeZone)) s = s.copyWith(timeZone: 'UTC');
    _settings = s;
    _clock = DayClock.of(s.timeZone, s.dayCutoffMinutes);
    _profile = await store.profile.load();
    _entries = await store.foodEntries.all();
    _metrics = await store.bodyMetrics.all();
    _presets = await store.foodPresets.all();
    _analyses = await store.aiAnalyses.recent();
    _workouts = await store.workouts.all();
    _plans = await store.workoutPlans.all();
    _combos = await store.mealCombos.all();
    notifyListeners();
  }

  // ------------------------------------------------------------- settings

  Future<void> saveSettings(AppSettings next) async {
    await store.settings.save(next);
    await load();
  }

  Future<void> saveProfile({required String name, required double? heightCm}) async {
    await store.profile.save(
      _profile.copyWith(displayName: name, heightCm: () => heightCm),
    );
    await load();
  }

  // ----------------------------------------------------------------- food

  List<FoodEntry> entriesOn(LogDay day) =>
      NutritionCalc.onDay(_entries, _clock, day);

  DaySummary summaryOn(LogDay day) =>
      DaySummary.of(entriesOn(day), _settings.goals);

  /// Daily nutrition of the [length] days before today; today is left out
  /// because it is not over yet.
  NutritionWindow nutritionWindow({int length = 7}) =>
      NutritionWindow.build(_entries, _clock, today.addDays(-1), length: length);

  /// The calendar week [weeksAgo] weeks before the current one.
  WeekReport week({int weeksAgo = 0, bool includeToday = false}) => WeekReport.build(
    entries: _entries,
    workouts: _workouts,
    weightDaily: body.weightDaily,
    clock: _clock,
    today: today,
    anyDay: today.addDays(-7 * weeksAgo),
    includeToday: includeToday,
  );

  /// Earliest day with a meal, measurement or workout; null when empty.
  LogDay? get firstRecordDay {
    final firsts = [
      if (_entries.isNotEmpty) _entries.first.eatenAt,
      if (_metrics.isNotEmpty) _metrics.first.measuredAt,
      if (_workouts.isNotEmpty) _workouts.first.doneAt,
    ];
    if (firsts.isEmpty) return null;
    return _clock.dayOf(firsts.reduce((a, b) => a.isBefore(b) ? a : b));
  }

  /// Default timestamp for a new record on [day]: now for today, otherwise the
  /// same wall-clock time on that day (back-filling).
  DateTime defaultInstant(LogDay day) =>
      day == today ? now().toUtc() : _clock.instantInDay(day, now());

  FoodEntry newEntry({
    required LogDay day,
    required MealType meal,
    required String name,
    required double amount,
    required String unit,
    required Nutrition nutrition,
    String note = '',
    String? presetId,
    String? aiAnalysisId,
    DateTime? eatenAt,
  }) => FoodEntry(
    id: SqliteStore.newId(),
    meta: RecordMeta.fresh(now()),
    eatenAt: eatenAt ?? defaultInstant(day),
    meal: meal,
    name: name,
    amount: amount,
    unit: unit,
    nutrition: nutrition,
    note: note,
    presetId: presetId,
    aiAnalysisId: aiAnalysisId,
  );

  /// The food saved for a scanned product code, if any.
  FoodPreset? presetByBarcode(String code) {
    for (final p in _presets) {
      if (p.barcode == code) return p;
    }
    return null;
  }

  /// Saves a new entry. With [remember] the food library learns it: an
  /// existing preset gets its usage bumped, an unknown food becomes a preset.
  /// [barcode] is remembered on that preset so the next scan finds it.
  Future<void> addEntry(FoodEntry entry, {bool remember = true, String? barcode}) async {
    var e = entry;
    if (remember) {
      final presetId = await _rememberPreset(e, barcode: barcode);
      e = FoodEntry(
        id: e.id,
        meta: e.meta,
        eatenAt: e.eatenAt,
        meal: e.meal,
        name: e.name,
        amount: e.amount,
        unit: e.unit,
        nutrition: e.nutrition,
        note: e.note,
        presetId: presetId,
        aiAnalysisId: e.aiAnalysisId,
      );
    }
    await store.foodEntries.upsert(e);
    await load();
  }

  Future<String> _rememberPreset(FoodEntry e, {String? barcode}) async {
    final t = now().toUtc();
    FoodPreset? match;
    for (final p in _presets) {
      if (p.id == e.presetId) {
        match = p;
        break;
      }
    }
    match ??= _presets.cast<FoodPreset?>().firstWhere(
      (p) => p!.name.trim().toLowerCase() == e.name.trim().toLowerCase(),
      orElse: () => null,
    );
    if (match != null) {
      await store.foodPresets.upsert(
        match.copyWith(
          usageCount: match.usageCount + 1,
          lastUsedAt: t,
          barcode: match.barcode ?? barcode,
          meta: match.meta.touched(t),
        ),
      );
      return match.id;
    }
    final preset = FoodPreset(
      id: SqliteStore.newId(),
      meta: RecordMeta.fresh(t),
      name: e.name.trim(),
      servingAmount: e.amount,
      servingUnit: e.unit,
      nutrition: e.nutrition,
      usageCount: 1,
      lastUsedAt: t,
      barcode: barcode,
    );
    await store.foodPresets.upsert(preset);
    return preset.id;
  }

  Future<void> updateEntry(FoodEntry entry) async {
    await store.foodEntries.upsert(entry.copyWith(meta: entry.meta.touched(now())));
    await load();
  }

  Future<void> deleteEntry(String id) async {
    await store.foodEntries.softDelete(id);
    await load();
  }

  /// Entries of the log day before [day].
  List<FoodEntry> previousDayEntries(LogDay day) => entriesOn(day.addDays(-1));

  /// The most recent meal (same log day + meal type) recorded before
  /// [before]; this is what "copy last meal" duplicates.
  List<FoodEntry> lastMealBefore(DateTime before) {
    FoodEntry? last;
    for (final e in _entries) {
      if (e.eatenAt.isBefore(before) &&
          (last == null || e.eatenAt.isAfter(last.eatenAt))) {
        last = e;
      }
    }
    if (last == null) return const [];
    final day = _clock.dayOf(last.eatenAt);
    return entriesOn(day).where((e) => e.meal == last!.meal).toList();
  }

  /// Duplicates [sources] onto [day] with new UUIDs, in one transaction.
  /// With [meal] every copy is filed under that meal; otherwise each keeps
  /// its own. Returns the number of entries created.
  Future<int> copyEntries(
    List<FoodEntry> sources,
    LogDay day, {
    MealType? meal,
  }) async {
    if (sources.isEmpty) return 0;
    final base = defaultInstant(day);
    final copies = [
      for (var i = 0; i < sources.length; i++)
        FoodEntry(
          id: SqliteStore.newId(),
          meta: RecordMeta.fresh(now()),
          // Keep the original order while staying inside the target day.
          eatenAt: base.add(Duration(milliseconds: i)),
          meal: meal ?? sources[i].meal,
          name: sources[i].name,
          amount: sources[i].amount,
          unit: sources[i].unit,
          nutrition: sources[i].nutrition,
          note: sources[i].note,
          presetId: sources[i].presetId,
        ),
    ];
    await store.foodEntries.insertAll(copies);
    await load();
    return copies.length;
  }

  /// Saves several new entries together: all of them or none.
  Future<void> addEntries(List<FoodEntry> entries) async {
    if (entries.isEmpty) return;
    await store.foodEntries.insertAll(entries);
    await load();
  }

  // --------------------------------------------------------------- combos

  /// Saves [items] as a combo. A combo with the same name is replaced.
  Future<void> saveCombo(String name, List<ComboItem> items) async {
    final n = name.trim();
    final same = comboNamed(n);
    await store.mealCombos.upsert(
      same?.copyWith(items: items, meta: same.meta.touched(now())) ??
          MealCombo(id: SqliteStore.newId(), meta: RecordMeta.fresh(now()), name: n, items: items),
    );
    await load();
  }

  MealCombo? comboNamed(String name) {
    final n = name.trim().toLowerCase();
    for (final c in _combos) {
      if (c.name.trim().toLowerCase() == n) return c;
    }
    return null;
  }

  Future<void> renameCombo(MealCombo combo, String name) async {
    await store.mealCombos.upsert(
      combo.copyWith(name: name.trim(), meta: combo.meta.touched(now())),
    );
    await load();
  }

  Future<void> deleteCombo(String id) async {
    await store.mealCombos.softDelete(id);
    await load();
  }

  /// Adds every food of [combo] to [day] and moves the combo to the front.
  Future<int> useCombo(MealCombo combo, {required LogDay day, required MealType meal}) async {
    final base = defaultInstant(day);
    await store.foodEntries.insertAll([
      for (final (i, c) in combo.items.indexed)
        newEntry(
          day: day,
          meal: meal,
          name: c.name,
          amount: c.amount,
          unit: c.unit,
          nutrition: c.nutrition,
          // Keep the order while staying inside the target day.
          eatenAt: base.add(Duration(milliseconds: i)),
        ),
    ]);
    await store.mealCombos.upsert(combo.copyWith(meta: combo.meta.touched(now())));
    await load();
    return combo.items.length;
  }

  /// Distinct recently eaten foods (latest first) for one-tap re-entry.
  List<FoodEntry> recentFoods({int limit = 12}) {
    final seen = <String>{};
    final out = <FoodEntry>[];
    for (final e in _entries.reversed) {
      if (seen.add(e.name.trim().toLowerCase())) out.add(e);
      if (out.length >= limit) break;
    }
    return out;
  }

  List<FoodPreset> searchPresets(String query, {bool favoritesOnly = false}) {
    final q = query.trim().toLowerCase();
    return _presets
        .where(
          (p) =>
              (!favoritesOnly || p.favorite) &&
              (q.isEmpty || p.name.toLowerCase().contains(q)),
        )
        .toList();
  }

  Future<void> savePreset(FoodPreset preset, {bool isNew = false}) async {
    await store.foodPresets.upsert(
      isNew ? preset : preset.copyWith(meta: preset.meta.touched(now())),
    );
    await load();
  }

  FoodPreset newPreset({
    required String name,
    required double servingAmount,
    required String servingUnit,
    required Nutrition nutrition,
  }) => FoodPreset(
    id: SqliteStore.newId(),
    meta: RecordMeta.fresh(now()),
    name: name,
    servingAmount: servingAmount,
    servingUnit: servingUnit,
    nutrition: nutrition,
  );

  Future<void> deletePreset(String id) async {
    await store.foodPresets.softDelete(id);
    await load();
  }

  // ----------------------------------------------------------------- body

  BodySnapshot get body => BodySnapshot(
    weightDaily: TrendCalc.dailyMeans(_metrics, _clock, (m) => m.weightKg),
    fatDaily: TrendCalc.dailyMeans(_metrics, _clock, (m) => m.bodyFatPct),
    today: today,
    heightCm: _profile.heightCm,
  );

  Future<void> addMetric({
    required DateTime measuredAt,
    double? weightKg,
    double? bodyFatPct,
    String note = '',
    String source = 'manual',
    String? aiAnalysisId,
  }) async {
    await store.bodyMetrics.upsert(
      BodyMetric(
        id: SqliteStore.newId(),
        meta: RecordMeta.fresh(now()),
        measuredAt: measuredAt.toUtc(),
        weightKg: weightKg,
        bodyFatPct: bodyFatPct,
        note: note,
        source: source,
        aiAnalysisId: aiAnalysisId,
      ),
    );
    await load();
  }

  Future<void> updateMetric(BodyMetric metric) async {
    await store.bodyMetrics.upsert(
      metric.copyWith(meta: metric.meta.touched(now())),
    );
    await load();
  }

  Future<void> deleteMetric(String id) async {
    await store.bodyMetrics.softDelete(id);
    await load();
  }

  // -------------------------------------------------------------- workout

  List<Workout> workoutsOn(LogDay day) {
    final start = _clock.startOf(day), end = _clock.endOf(day);
    return [
      for (final w in _workouts)
        if (!w.doneAt.isBefore(start) && w.doneAt.isBefore(end)) w,
    ];
  }

  /// kcal burned on [day] from workouts that have a number.
  double burnedOn(LogDay day) =>
      workoutsOn(day).fold(0, (s, w) => s + (w.calories ?? 0));

  /// The latest weight, for the optional kcal estimate.
  double? get latestWeightKg => body.latestWeight?.value;

  Workout newWorkout({
    required LogDay day,
    required WorkoutKind kind,
    required String name,
    double? durationMin,
    double? distanceKm,
    double? calories,
    int? sets,
    int? reps,
    double? weightKg,
    String note = '',
    String source = 'manual',
    String? aiAnalysisId,
    DateTime? doneAt,
  }) => Workout(
    id: SqliteStore.newId(),
    meta: RecordMeta.fresh(now()),
    doneAt: doneAt ?? defaultInstant(day),
    kind: kind,
    name: name,
    durationMin: durationMin,
    distanceKm: distanceKm,
    calories: calories,
    sets: sets,
    reps: reps,
    weightKg: weightKg,
    note: note,
    source: source,
    aiAnalysisId: aiAnalysisId,
  );

  /// Saves all or nothing.
  Future<void> addWorkouts(List<Workout> list) async {
    if (list.isEmpty) return;
    await store.workouts.insertAll(list);
    await load();
  }

  Future<void> updateWorkout(Workout w) async {
    await store.workouts.upsert(w.copyWith(meta: w.meta.touched(now())));
    await load();
  }

  Future<void> deleteWorkout(String id) async {
    await store.workouts.softDelete(id);
    await load();
  }

  /// Exercise names used before, most recent first (for quick re-entry).
  List<Workout> recentWorkoutNames({int limit = 12}) {
    final seen = <String>{};
    final out = <Workout>[];
    for (final w in _workouts.reversed) {
      if (seen.add(w.name.trim().toLowerCase())) out.add(w);
      if (out.length >= limit) break;
    }
    return out;
  }

  WorkoutPlan newPlan({
    required String name,
    required List<PlanItem> items,
    String notes = '',
    String source = 'manual',
  }) => WorkoutPlan(
    id: SqliteStore.newId(),
    meta: RecordMeta.fresh(now()),
    name: name,
    items: items,
    notes: notes,
    source: source,
  );

  Future<void> savePlan(WorkoutPlan plan, {bool isNew = false}) async {
    await store.workoutPlans.upsert(isNew ? plan : plan.copyWith(meta: plan.meta.touched(now())));
    await load();
  }

  Future<void> deletePlan(String id) async {
    await store.workoutPlans.softDelete(id);
    await load();
  }

  // ------------------------------------------------------------------- AI

  /// Records what the model returned as a draft. This never creates food or
  /// body records; only confirmation in the UI does.
  Future<AiAnalysis> recordAnalysis({
    required AiKind kind,
    required String provider,
    required String model,
    required String inputText,
    required String resultJson,
    String? imageSha256,
  }) async {
    final a = AiAnalysis(
      id: SqliteStore.newId(),
      meta: RecordMeta.fresh(now()),
      kind: kind,
      provider: provider,
      model: model,
      inputText: inputText,
      inputImageSha256: imageSha256,
      resultJson: resultJson,
    );
    await store.aiAnalyses.upsert(a);
    _analyses = await store.aiAnalyses.recent();
    notifyListeners();
    return a;
  }

  Future<void> resolveAnalysis(AiAnalysis a, AiStatus status) async {
    await store.aiAnalyses.upsert(a.withStatus(status, now()));
    _analyses = await store.aiAnalyses.recent();
    notifyListeners();
  }

  // ----------------------------------------------------------------- chat

  Future<List<ChatMessage>> chatOn(String day) => store.chat.forDay(day);

  Future<List<({String day, int count, int bytes})>> chatDays() => store.chat.days();

  /// Saves one question and its answer together (a failed question is not
  /// stored, so nothing is left half-finished).
  Future<void> saveChatExchange({
    required String day,
    required String question,
    required int photoCount,
    required String answer,
    required String provider,
  }) async {
    final t = now();
    await store.chat.addAll([
      ChatMessage(
        id: SqliteStore.newId(),
        meta: RecordMeta.fresh(t),
        day: day,
        fromUser: true,
        text: question,
        photoCount: photoCount,
        provider: provider,
      ),
      ChatMessage(
        id: SqliteStore.newId(),
        meta: RecordMeta.fresh(t.add(const Duration(milliseconds: 1))),
        day: day,
        fromUser: false,
        text: answer,
        provider: provider,
      ),
    ]);
    notifyListeners(); // lets automatic cloud sync pick it up
  }

  Future<void> deleteChatDay(String day) async {
    await store.chat.deleteDay(day);
    notifyListeners();
  }

  Future<void> deleteAllChats() async {
    await store.chat.deleteAll();
    notifyListeners();
  }

  // --------------------------------------------------------------- backup

  /// Restores [bundle] over the local database. A recovery copy of the
  /// current data is written first; if that fails nothing is replaced.
  Future<void> restoreBackup(BackupBundle bundle) async {
    final Uint8List current = await backup.exportBytes();
    try {
      await recovery.save(current);
    } catch (e) {
      throw BackupException('無法寫入還原前的本機復原副本，已取消還原，本機資料未變更。（$e）');
    }
    await backup.restore(bundle);
    await load();
  }
}
