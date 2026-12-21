import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../models/app_settings.dart';
import '../models/meal_combo.dart';
import '../models/records.dart';
import '../models/workout.dart';
import 'repositories.dart';

typedef Clock = DateTime Function();

/// LocalSQLiteRepository: the offline-first implementation of [DataStore].
class SqliteStore implements DataStore {
  SqliteStore(this.db, {Clock? clock}) : clock = clock ?? DateTime.now {
    profile = _SqliteProfile(this);
    bodyMetrics = _SqliteBodyMetrics(this);
    foodEntries = _SqliteFoodEntries(this);
    foodPresets = _SqliteFoodPresets(this);
    settings = _SqliteSettings(this);
    aiAnalyses = _SqliteAiAnalyses(this);
    chat = _SqliteChat(this);
    workouts = _SqliteWorkouts(this);
    workoutPlans = _SqliteWorkoutPlans(this);
    mealCombos = _SqliteMealCombos(this);
  }

  final Database db;
  final Clock clock;
  static const _uuid = Uuid();
  static String newId() => _uuid.v4();

  @override
  late final ProfileRepository profile;
  @override
  late final BodyMetricRepository bodyMetrics;
  @override
  late final FoodEntryRepository foodEntries;
  @override
  late final FoodPresetRepository foodPresets;
  @override
  late final SettingsRepository settings;
  @override
  late final AiAnalysisRepository aiAnalyses;
  @override
  late final ChatRepository chat;
  @override
  late final WorkoutRepository workouts;
  @override
  late final WorkoutPlanRepository workoutPlans;
  @override
  late final MealComboRepository mealCombos;

  Future<void> _upsert(String table, Map<String, Object?> row) =>
      db.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Soft delete: keeps a tombstone so a future sync can propagate removal.
  Future<void> _softDelete(String table, String id) async {
    final now = clock().toUtc().millisecondsSinceEpoch;
    await db.rawUpdate(
      'UPDATE $table SET deleted_at = ?, updated_at = ?, '
      'sync_version = sync_version + 1 WHERE id = ? AND deleted_at IS NULL',
      [now, now, id],
    );
  }

  Future<List<Map<String, Object?>>> _live(
    String table, {
    String? where,
    List<Object?>? args,
    String? orderBy,
    int? limit,
  }) => db.query(
    table,
    where: where == null ? 'deleted_at IS NULL' : 'deleted_at IS NULL AND $where',
    whereArgs: args,
    orderBy: orderBy,
    limit: limit,
  );

  @override
  Future<Map<String, List<Map<String, Object?>>>> exportRows() async {
    final out = <String, List<Map<String, Object?>>>{};
    await db.transaction((txn) async {
      for (final t in Tables.all) {
        final rows = await txn.query(t, orderBy: 'created_at, id');
        out[t] = [for (final r in rows) Map<String, Object?>.of(r)];
      }
    });
    return out;
  }

  @override
  Future<void> replaceAll(Map<String, List<Map<String, Object?>>> rows) =>
      db.transaction((txn) async {
        for (final t in Tables.all.reversed) {
          await txn.delete(t);
        }
        for (final t in Tables.all) {
          final batch = txn.batch();
          for (final r in rows[t] ?? const <Map<String, Object?>>[]) {
            batch.insert(t, r);
          }
          await batch.commit(noResult: true);
        }
      });

  @override
  Future<void> close() => db.close();
}

class _SqliteChat implements ChatRepository {
  _SqliteChat(this.s);
  final SqliteStore s;

  @override
  Future<List<ChatMessage>> forDay(String day) async => [
    for (final r in await s._live(
      Tables.chatMessages,
      where: 'day = ?',
      args: [day],
      orderBy: 'created_at, id',
    ))
      ChatMessage.fromRow(r),
  ];

  @override
  Future<List<({String day, int count, int bytes})>> days() async {
    final rows = await s.db.rawQuery(
      'SELECT day, COUNT(*) AS n, SUM(LENGTH(CAST(text AS BLOB))) AS b '
      'FROM ${Tables.chatMessages} WHERE deleted_at IS NULL '
      'GROUP BY day ORDER BY day DESC',
    );
    return [
      for (final r in rows)
        (day: r['day'] as String, count: r['n'] as int, bytes: (r['b'] as int?) ?? 0),
    ];
  }

  @override
  Future<void> addAll(List<ChatMessage> messages) => s.db.transaction((txn) async {
    for (final m in messages) {
      await txn.insert(Tables.chatMessages, m.toRow());
    }
  });

  @override
  Future<void> deleteDay(String day) =>
      s.db.delete(Tables.chatMessages, where: 'day = ?', whereArgs: [day]);

  @override
  Future<void> deleteAll() => s.db.delete(Tables.chatMessages);
}

class _SqliteProfile implements ProfileRepository {
  _SqliteProfile(this.s);
  final SqliteStore s;

  @override
  Future<Profile> load() async {
    final rows = await s._live(Tables.profile, orderBy: 'created_at', limit: 1);
    if (rows.isNotEmpty) return Profile.fromRow(rows.first);
    final p = Profile(id: SqliteStore.newId(), meta: RecordMeta.fresh(s.clock()));
    await s._upsert(Tables.profile, p.toRow());
    return p;
  }

  @override
  Future<void> save(Profile profile) => s._upsert(
    Tables.profile,
    profile.copyWith(meta: profile.meta.touched(s.clock())).toRow(),
  );
}

class _SqliteBodyMetrics implements BodyMetricRepository {
  _SqliteBodyMetrics(this.s);
  final SqliteStore s;

  @override
  Future<List<BodyMetric>> all() async => [
    for (final r in await s._live(Tables.bodyMetrics, orderBy: 'measured_at'))
      BodyMetric.fromRow(r),
  ];

  @override
  Future<List<BodyMetric>> between(DateTime start, DateTime end) async => [
    for (final r in await s._live(
      Tables.bodyMetrics,
      where: 'measured_at >= ? AND measured_at < ?',
      args: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
      orderBy: 'measured_at',
    ))
      BodyMetric.fromRow(r),
  ];

  @override
  Future<void> upsert(BodyMetric metric) =>
      s._upsert(Tables.bodyMetrics, metric.toRow());

  @override
  Future<void> softDelete(String id) => s._softDelete(Tables.bodyMetrics, id);
}

class _SqliteFoodEntries implements FoodEntryRepository {
  _SqliteFoodEntries(this.s);
  final SqliteStore s;

  @override
  Future<List<FoodEntry>> all() async => [
    for (final r in await s._live(Tables.foodEntries, orderBy: 'eaten_at'))
      FoodEntry.fromRow(r),
  ];

  @override
  Future<List<FoodEntry>> between(DateTime start, DateTime end) async => [
    for (final r in await s._live(
      Tables.foodEntries,
      where: 'eaten_at >= ? AND eaten_at < ?',
      args: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
      orderBy: 'eaten_at',
    ))
      FoodEntry.fromRow(r),
  ];

  @override
  Future<void> upsert(FoodEntry entry) =>
      s._upsert(Tables.foodEntries, entry.toRow());

  @override
  Future<void> insertAll(List<FoodEntry> entries) =>
      s.db.transaction((txn) async {
        for (final e in entries) {
          await txn.insert(Tables.foodEntries, e.toRow());
        }
      });

  @override
  Future<void> softDelete(String id) => s._softDelete(Tables.foodEntries, id);
}

class _SqliteFoodPresets implements FoodPresetRepository {
  _SqliteFoodPresets(this.s);
  final SqliteStore s;

  @override
  Future<List<FoodPreset>> all() async => [
    for (final r in await s._live(
      Tables.foodPresets,
      orderBy: 'usage_count DESC, last_used_at DESC, name',
    ))
      FoodPreset.fromRow(r),
  ];

  @override
  Future<void> upsert(FoodPreset preset) =>
      s._upsert(Tables.foodPresets, preset.toRow());

  @override
  Future<void> softDelete(String id) => s._softDelete(Tables.foodPresets, id);
}

class _SqliteSettings implements SettingsRepository {
  _SqliteSettings(this.s);
  final SqliteStore s;

  @override
  Future<AppSettings> load(AppSettings fallback) async {
    final rows = await s._live(Tables.settings);
    final map = {
      for (final r in rows) r['key'] as String: r['value'] as String,
    };
    try {
      return AppSettings.fromMap(map, fallback);
    } on FormatException {
      return fallback;
    }
  }

  @override
  Future<void> save(AppSettings settings) => s.db.transaction((txn) async {
    final now = s.clock();
    final existing = {
      for (final r in await txn.query(Tables.settings))
        r['key'] as String: SettingRow.fromRow(r),
    };
    for (final e in settings.toMap().entries) {
      final old = existing[e.key];
      if (old != null && old.value == e.value && !old.meta.isDeleted) continue;
      final row = SettingRow(
        id: old?.id ?? SqliteStore.newId(),
        meta: old == null
            ? RecordMeta.fresh(now)
            : RecordMeta(
                createdAt: old.meta.createdAt,
                updatedAt: now.toUtc(),
                syncVersion: old.meta.syncVersion + 1,
              ),
        key: e.key,
        value: e.value,
      );
      await txn.insert(
        Tables.settings,
        row.toRow(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  });
}

class _SqliteAiAnalyses implements AiAnalysisRepository {
  _SqliteAiAnalyses(this.s);
  final SqliteStore s;

  @override
  Future<List<AiAnalysis>> recent({int limit = 30}) async => [
    for (final r in await s._live(
      Tables.aiAnalyses,
      orderBy: 'created_at DESC',
      limit: limit,
    ))
      AiAnalysis.fromRow(r),
  ];

  @override
  Future<void> upsert(AiAnalysis analysis) =>
      s._upsert(Tables.aiAnalyses, analysis.toRow());
}

class _SqliteWorkouts implements WorkoutRepository {
  _SqliteWorkouts(this.s);
  final SqliteStore s;

  @override
  Future<List<Workout>> all() async => [
    for (final r in await s._live(Tables.workouts, orderBy: 'done_at')) Workout.fromRow(r),
  ];

  @override
  Future<void> upsert(Workout workout) => s._upsert(Tables.workouts, workout.toRow());

  @override
  Future<void> insertAll(List<Workout> workouts) => s.db.transaction((txn) async {
    for (final w in workouts) {
      await txn.insert(Tables.workouts, w.toRow());
    }
  });

  @override
  Future<void> softDelete(String id) => s._softDelete(Tables.workouts, id);
}

class _SqliteMealCombos implements MealComboRepository {
  _SqliteMealCombos(this.s);
  final SqliteStore s;

  @override
  Future<List<MealCombo>> all() async => [
    for (final r in await s._live(Tables.mealCombos, orderBy: 'updated_at DESC'))
      MealCombo.fromRow(r),
  ];

  @override
  Future<void> upsert(MealCombo combo) => s._upsert(Tables.mealCombos, combo.toRow());

  @override
  Future<void> softDelete(String id) => s._softDelete(Tables.mealCombos, id);
}

class _SqliteWorkoutPlans implements WorkoutPlanRepository {
  _SqliteWorkoutPlans(this.s);
  final SqliteStore s;

  @override
  Future<List<WorkoutPlan>> all() async => [
    for (final r in await s._live(Tables.workoutPlans, orderBy: 'updated_at DESC'))
      WorkoutPlan.fromRow(r),
  ];

  @override
  Future<void> upsert(WorkoutPlan plan) => s._upsert(Tables.workoutPlans, plan.toRow());

  @override
  Future<void> softDelete(String id) => s._softDelete(Tables.workoutPlans, id);
}
