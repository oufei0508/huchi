import '../models/app_settings.dart';
import '../models/meal_combo.dart';
import '../models/records.dart';
import '../models/workout.dart';

/// Storage contracts. The UI and services only see these interfaces; today
/// they are backed by SQLite, later a CloudRepository / SyncRepository can
/// implement or wrap the same contracts without touching callers.

abstract interface class ProfileRepository {
  /// The single profile row, created on first use.
  Future<Profile> load();
  Future<void> save(Profile profile);
}

abstract interface class BodyMetricRepository {
  Future<List<BodyMetric>> all();
  Future<List<BodyMetric>> between(DateTime start, DateTime end);
  Future<void> upsert(BodyMetric metric);
  Future<void> softDelete(String id);
}

abstract interface class FoodEntryRepository {
  Future<List<FoodEntry>> all();
  Future<List<FoodEntry>> between(DateTime start, DateTime end);
  Future<void> upsert(FoodEntry entry);

  /// Inserts every entry or none (single transaction).
  Future<void> insertAll(List<FoodEntry> entries);
  Future<void> softDelete(String id);
}

abstract interface class FoodPresetRepository {
  /// Ordered by usageCount desc, then lastUsedAt desc.
  Future<List<FoodPreset>> all();
  Future<void> upsert(FoodPreset preset);
  Future<void> softDelete(String id);
}

abstract interface class SettingsRepository {
  Future<AppSettings> load(AppSettings fallback);
  Future<void> save(AppSettings settings);
}

abstract interface class AiAnalysisRepository {
  Future<List<AiAnalysis>> recent({int limit = 30});
  Future<void> upsert(AiAnalysis analysis);
}

/// Whole-database access for backup / restore.
abstract interface class SnapshotStore {
  /// Every row of every table (tombstones included), keyed by table name.
  Future<Map<String, List<Map<String, Object?>>>> exportRows();

  /// Replaces all tables inside one transaction; any failure rolls back.
  Future<void> replaceAll(Map<String, List<Map<String, Object?>>> rows);
}

/// Everything the app needs from storage.
abstract interface class DataStore implements SnapshotStore {
  ProfileRepository get profile;
  BodyMetricRepository get bodyMetrics;
  FoodEntryRepository get foodEntries;
  FoodPresetRepository get foodPresets;
  SettingsRepository get settings;
  AiAnalysisRepository get aiAnalyses;
  ChatRepository get chat;
  WorkoutRepository get workouts;
  WorkoutPlanRepository get workoutPlans;
  MealComboRepository get mealCombos;
  Future<void> close();
}

abstract interface class WorkoutRepository {
  /// Ordered by doneAt.
  Future<List<Workout>> all();
  Future<void> upsert(Workout workout);

  /// Inserts every workout or none (single transaction).
  Future<void> insertAll(List<Workout> workouts);
  Future<void> softDelete(String id);
}

abstract interface class WorkoutPlanRepository {
  /// Most recently changed first.
  Future<List<WorkoutPlan>> all();
  Future<void> upsert(WorkoutPlan plan);
  Future<void> softDelete(String id);
}

abstract interface class MealComboRepository {
  /// Most recently used or changed first.
  Future<List<MealCombo>> all();
  Future<void> upsert(MealCombo combo);
  Future<void> softDelete(String id);
}

/// Chat history per log day.
abstract interface class ChatRepository {
  Future<List<ChatMessage>> forDay(String day);

  /// Days with messages, newest first: message count and stored text bytes.
  Future<List<({String day, int count, int bytes})>> days();
  Future<void> addAll(List<ChatMessage> messages);

  /// Removes the rows for good (no tombstones: the history should stay small).
  Future<void> deleteDay(String day);
  Future<void> deleteAll();
}

/// Port reserved for future Windows ↔ Android sync (Supabase, Firebase or a
/// self-hosted API). Nothing implements it yet; rows already carry the
/// updatedAt / deletedAt / syncVersion a real implementation would need.
abstract interface class SyncRepository {
  /// Rows changed locally after [since].
  Future<Map<String, List<Map<String, Object?>>>> localChanges(DateTime since);

  /// Applies remote rows using the implementation's conflict policy.
  Future<void> applyRemote(Map<String, List<Map<String, Object?>>> rows);
}
