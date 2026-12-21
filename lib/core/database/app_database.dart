import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as mobile;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Versioned SQLite schema, identical on every platform.
///
/// Every table has a UUID text primary key (no AUTOINCREMENT) plus
/// created_at / updated_at / deleted_at / sync_version so records can be
/// merged across devices later. Times are UTC milliseconds since epoch.
abstract final class AppDatabase {
  static const schemaVersion = 5;
  static const fileName = 'shiji.db';

  static const _meta = '''
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 0''';

  static const _nutrition = '''
    calories REAL NOT NULL,
    protein REAL NOT NULL,
    fat REAL NOT NULL,
    carbs REAL NOT NULL,
    fiber REAL,
    sugar REAL,
    sodium REAL''';

  static const createStatements = [
    '''CREATE TABLE profile(
    id TEXT PRIMARY KEY NOT NULL,
    display_name TEXT NOT NULL DEFAULT '',
    height_cm REAL,
    $_meta)''',
    '''CREATE TABLE settings(
    id TEXT PRIMARY KEY NOT NULL,
    key TEXT NOT NULL UNIQUE,
    value TEXT NOT NULL,
    $_meta)''',
    '''CREATE TABLE ai_analyses(
    id TEXT PRIMARY KEY NOT NULL,
    kind TEXT NOT NULL,
    provider TEXT NOT NULL,
    model TEXT NOT NULL,
    input_text TEXT NOT NULL,
    input_image_sha256 TEXT,
    result_json TEXT NOT NULL,
    status TEXT NOT NULL,
    confirmed_at INTEGER,
    $_meta)''',
    '''CREATE TABLE food_presets(
    id TEXT PRIMARY KEY NOT NULL,
    name TEXT NOT NULL,
    serving_amount REAL NOT NULL,
    serving_unit TEXT NOT NULL,
    $_nutrition,
    usage_count INTEGER NOT NULL DEFAULT 0,
    last_used_at INTEGER,
    favorite INTEGER NOT NULL DEFAULT 0,
    barcode TEXT,
    $_meta)''',
    '''CREATE TABLE body_metrics(
    id TEXT PRIMARY KEY NOT NULL,
    measured_at INTEGER NOT NULL,
    weight_kg REAL,
    body_fat_pct REAL,
    note TEXT NOT NULL DEFAULT '',
    source TEXT NOT NULL DEFAULT 'manual',
    ai_analysis_id TEXT,
    $_meta)''',
    '''CREATE TABLE food_entries(
    id TEXT PRIMARY KEY NOT NULL,
    eaten_at INTEGER NOT NULL,
    meal TEXT NOT NULL,
    name TEXT NOT NULL,
    amount REAL NOT NULL,
    unit TEXT NOT NULL,
    $_nutrition,
    note TEXT NOT NULL DEFAULT '',
    preset_id TEXT,
    ai_analysis_id TEXT,
    $_meta)''',
    'CREATE INDEX idx_food_entries_eaten_at ON food_entries(eaten_at)',
    'CREATE INDEX idx_body_metrics_measured_at ON body_metrics(measured_at)',
    'CREATE INDEX idx_food_presets_usage ON food_presets(usage_count DESC, last_used_at DESC)',
    ...chatStatements,
    'CREATE INDEX idx_food_presets_barcode ON food_presets(barcode)',
    ...workoutStatements,
    ...comboStatements,
  ];

  /// Schema 5: meals eaten often.
  static const comboStatements = [
    '''CREATE TABLE meal_combos(
    id TEXT PRIMARY KEY NOT NULL,
    name TEXT NOT NULL,
    items_json TEXT NOT NULL,
    $_meta)''',
  ];

  /// Schema 4: workouts and training plans.
  static const workoutStatements = [
    '''CREATE TABLE workouts(
    id TEXT PRIMARY KEY NOT NULL,
    done_at INTEGER NOT NULL,
    kind TEXT NOT NULL,
    name TEXT NOT NULL,
    duration_min REAL,
    distance_km REAL,
    calories REAL,
    sets INTEGER,
    reps INTEGER,
    weight_kg REAL,
    note TEXT NOT NULL DEFAULT '',
    source TEXT NOT NULL DEFAULT 'manual',
    ai_analysis_id TEXT,
    $_meta)''',
    'CREATE INDEX idx_workouts_done_at ON workouts(done_at)',
    '''CREATE TABLE workout_plans(
    id TEXT PRIMARY KEY NOT NULL,
    name TEXT NOT NULL,
    items_json TEXT NOT NULL,
    notes TEXT NOT NULL DEFAULT '',
    source TEXT NOT NULL DEFAULT 'manual',
    $_meta)''',
  ];

  /// Schema 2: chat history (text only).
  static const chatStatements = [
    '''CREATE TABLE chat_messages(
    id TEXT PRIMARY KEY NOT NULL,
    day TEXT NOT NULL,
    role TEXT NOT NULL,
    text TEXT NOT NULL,
    photo_count INTEGER NOT NULL DEFAULT 0,
    provider TEXT NOT NULL DEFAULT '',
    $_meta)''',
    'CREATE INDEX idx_chat_messages_day ON chat_messages(day, created_at)',
  ];

  /// sqflite on Android / iOS, sqflite_common_ffi on desktop — same schema and
  /// same repository code above it.
  static DatabaseFactory get platformFactory {
    if (Platform.isAndroid || Platform.isIOS) return mobile.databaseFactory;
    sqfliteFfiInit();
    return databaseFactoryFfi;
  }

  /// Directory holding the database and recovery copies. It lives in the
  /// platform's application-support location under this app's own identity
  /// (Windows: %APPDATA%\Oufei\Huchi, Android: app-private storage), so
  /// it never collides with another build installed side by side.
  /// Windows only, once: before 1.7.0 the data lived in
  /// %APPDATA%\ClaudeBuild\Shiji. If the new folder has no database yet and
  /// the old one has, copy everything over (database, recovery copies,
  /// encrypted credentials) so nothing is lost. The old folder is left as is.
  /// Returns true when data was copied.
  static Future<bool> migrateLegacyWindowsData() async {
    if (!Platform.isWindows) return false;
    final dir = await getApplicationSupportDirectory();
    if (File(p.join(dir.path, fileName)).existsSync()) return false;
    final legacy = Directory(p.join(dir.parent.parent.path, 'ClaudeBuild', 'Shiji'));
    return copyLegacyData(legacy, dir);
  }

  /// Copies [legacy] into [target] (skipping the claude-work scratch folder)
  /// when [target] has no database and [legacy] has one.
  static bool copyLegacyData(Directory legacy, Directory target) {
    final dir = target;
    if (File(p.join(dir.path, fileName)).existsSync()) return false;
    if (!File(p.join(legacy.path, fileName)).existsSync()) return false;
    dir.createSync(recursive: true);
    for (final e in legacy.listSync(recursive: true, followLinks: false)) {
      final rel = p.relative(e.path, from: legacy.path);
      if (rel.split(p.separator).first == 'claude-work') continue;
      final target = p.join(dir.path, rel);
      if (e is Directory) {
        Directory(target).createSync(recursive: true);
      } else if (e is File) {
        Directory(p.dirname(target)).createSync(recursive: true);
        e.copySync(target);
      }
    }
    return true;
  }

  static Future<Directory> dataDirectory() async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return dir;
  }

  static Future<Database> open({
    DatabaseFactory? factory,
    String? path,
    bool singleInstance = true,
  }) async {
    final f = factory ?? platformFactory;
    final file = path ?? p.join((await dataDirectory()).path, fileName);
    return f.openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        singleInstance: singleInstance,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = OFF'),
        onCreate: (db, _) async {
          for (final sql in createStatements) {
            await db.execute(sql);
          }
        },
        onUpgrade: (db, from, to) async {
          if (from < 2) {
            for (final sql in chatStatements) {
              await db.execute(sql);
            }
          }
          if (from < 3) {
            // Schema 3: barcode on food presets.
            await db.execute('ALTER TABLE food_presets ADD COLUMN barcode TEXT');
            await db.execute('CREATE INDEX idx_food_presets_barcode ON food_presets(barcode)');
          }
          if (from < 4) {
            for (final sql in workoutStatements) {
              await db.execute(sql);
            }
          }
          if (from < 5) {
            for (final sql in comboStatements) {
              await db.execute(sql);
            }
          }
        },
      ),
    );
  }
}
