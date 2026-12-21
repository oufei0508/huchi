import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../database/app_database.dart';
import '../models/app_settings.dart';
import '../models/meal_combo.dart';
import '../models/records.dart';
import '../models/workout.dart';
import '../repositories/repositories.dart';
import 'day_boundary.dart';

/// A backup that has passed every validation step and is safe to restore.
class BackupBundle {
  BackupBundle(this.rows, this.exportedAt);

  /// Normalised rows (only known columns), keyed by table name.
  final Map<String, List<Map<String, Object?>>> rows;
  final DateTime? exportedAt;

  /// Live (non-deleted) record counts for the confirmation dialog.
  Map<String, int> get counts => {
    for (final t in Tables.all)
      t: rows[t]!.where((r) => r['deleted_at'] == null).length,
  };

  static const tableLabels = {
    Tables.profile: '個人資料',
    Tables.settings: '設定項目',
    Tables.aiAnalyses: 'AI 分析紀錄',
    Tables.foodPresets: '食品庫',
    Tables.bodyMetrics: '體態紀錄',
    Tables.foodEntries: '飲食紀錄',
    Tables.chatMessages: '聊天紀錄',
    Tables.workouts: '運動紀錄',
    Tables.workoutPlans: '訓練菜單',
    Tables.mealCombos: '常吃組合',
  };

  String get summary => [
    for (final t in [
      Tables.foodEntries,
      Tables.bodyMetrics,
      Tables.foodPresets,
      Tables.aiAnalyses,
      Tables.chatMessages,
      Tables.workouts,
      Tables.workoutPlans,
      Tables.mealCombos,
    ])
      '${tableLabels[t]} ${counts[t]} 筆',
  ].join('、');
}

class BackupException implements Exception {
  BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Full-data JSON backup / restore. Credentials are never part of a backup:
/// they live in secure storage, not in SQLite.
class BackupService {
  BackupService(this.store, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final SnapshotStore store;
  final DateTime Function() _clock;

  static const format = 'huchi.backup';

  /// Written by versions before 1.7.0; still accepted for restore.
  static const legacyFormats = {'shiji-claude.backup'};
  static const formatVersion = 1;
  static const maxBytes = 50 * 1024 * 1024;

  /// Serialises every table (tombstones included) as UTF-8 JSON.
  Future<Uint8List> exportBytes() async {
    final rows = await store.exportRows();
    final doc = {
      'format': format,
      'formatVersion': formatVersion,
      'schemaVersion': AppDatabase.schemaVersion,
      'exportedAt': _clock().toUtc().toIso8601String(),
      'tables': rows,
    };
    return Uint8List.fromList(
      utf8.encode(const JsonEncoder.withIndent(' ').convert(doc)),
    );
  }

  static String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

  /// Hash of the data only (no export time), so an unchanged database gives
  /// the same value and automatic sync can skip the upload.
  Future<String> contentFingerprint() async =>
      sha256Hex(utf8.encode(jsonEncode(await store.exportRows())));

  /// Parses and fully validates backup bytes without touching the database.
  static BackupBundle parse(List<int> bytes) {
    if (bytes.length > maxBytes) throw BackupException('備份檔超過 50 MB 上限');
    final Object? doc;
    try {
      doc = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw BackupException('檔案不是有效的 JSON');
    }
    if (doc is! Map<String, Object?>) throw BackupException('備份格式錯誤');
    if (doc['format'] != format && !legacyFormats.contains(doc['format'])) {
      throw BackupException('這不是狐吃的備份檔');
    }
    final fv = doc['formatVersion'], sv = doc['schemaVersion'];
    if (fv is! int || fv < 1 || fv > formatVersion) {
      throw BackupException('備份格式版本不受支援：$fv');
    }
    if (sv is! int || sv < 1 || sv > AppDatabase.schemaVersion) {
      throw BackupException('備份來自較新的資料庫版本（$sv），請先更新 App');
    }
    final tables = doc['tables'];
    if (tables is! Map<String, Object?>) throw BackupException('備份缺少資料表');

    try {
      final rows = <String, List<Map<String, Object?>>>{};
      final ids = <String, Set<String>>{};
      for (final t in Tables.all) {
        // Backups made before a table existed simply have none of its rows.
        final list = tables[t] ?? (Tables.addedLater.contains(t) ? const <Object?>[] : null);
        if (list is! List) throw FormatException('缺少資料表 $t');
        final seen = <String>{};
        rows[t] = [
          for (final raw in list)
            () {
              if (raw is! Map<String, Object?>) {
                throw FormatException('$t 含有非物件資料');
              }
              final row = _normalise(t, raw);
              if (!seen.add(row['id'] as String)) {
                throw FormatException('$t 有重複的 id ${row['id']}');
              }
              return row;
            }(),
        ];
        ids[t] = seen;
      }
      _checkReferences(rows, ids);
      _checkSettings(rows[Tables.settings]!);
      if (rows[Tables.profile]!.where((r) => r['deleted_at'] == null).length >
          1) {
        throw const FormatException('profile 只能有一筆有效資料');
      }
      final at = doc['exportedAt'];
      return BackupBundle(rows, at is String ? DateTime.tryParse(at) : null);
    } on FormatException catch (e) {
      throw BackupException('備份內容驗證失敗：${e.message}');
    }
  }

  /// Round-trips each row through its typed model: validates every field and
  /// drops unknown columns.
  static Map<String, Object?> _normalise(String table, Map<String, Object?> r) =>
      switch (table) {
        Tables.profile => Profile.fromRow(r).toRow(),
        Tables.settings => SettingRow.fromRow(r).toRow(),
        Tables.aiAnalyses => AiAnalysis.fromRow(r).toRow(),
        Tables.foodPresets => FoodPreset.fromRow(r).toRow(),
        Tables.bodyMetrics => BodyMetric.fromRow(r).toRow(),
        Tables.foodEntries => FoodEntry.fromRow(r).toRow(),
        Tables.chatMessages => ChatMessage.fromRow(r).toRow(),
        Tables.workouts => Workout.fromRow(r).toRow(),
        Tables.workoutPlans => WorkoutPlan.fromRow(r).toRow(),
        Tables.mealCombos => MealCombo.fromRow(r).toRow(),
        _ => throw FormatException('未知的資料表 $table'),
      };

  static void _checkReferences(
    Map<String, List<Map<String, Object?>>> rows,
    Map<String, Set<String>> ids,
  ) {
    void check(String table, String column, String target) {
      for (final r in rows[table]!) {
        final ref = r[column];
        if (ref != null && !ids[target]!.contains(ref)) {
          throw FormatException('$table.$column 指向不存在的 $target 紀錄');
        }
      }
    }

    check(Tables.foodEntries, 'preset_id', Tables.foodPresets);
    check(Tables.foodEntries, 'ai_analysis_id', Tables.aiAnalyses);
    check(Tables.bodyMetrics, 'ai_analysis_id', Tables.aiAnalyses);
    check(Tables.workouts, 'ai_analysis_id', Tables.aiAnalyses);
  }

  static void _checkSettings(List<Map<String, Object?>> rows) {
    final map = <String, String>{};
    for (final r in rows) {
      if (r['deleted_at'] != null) continue;
      final key = r['key'] as String;
      if (map.containsKey(key)) throw FormatException('settings 重複的鍵 $key');
      map[key] = r['value'] as String;
    }
    final s = AppSettings.fromMap(map, AppSettings.defaults('UTC'));
    if (!DayClock.isValidZone(s.timeZone)) {
      throw FormatException('settings.time_zone 不是有效的 IANA 時區：${s.timeZone}');
    }
  }

  /// Replaces the whole database with [bundle] in one SQLite transaction.
  /// This is a full replacement, not a merge.
  Future<void> restore(BackupBundle bundle) => store.replaceAll(bundle.rows);
}
