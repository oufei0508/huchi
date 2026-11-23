import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/app/app_state.dart';
import 'package:shiji/core/models/app_settings.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/repositories/sqlite_store.dart';
import 'package:shiji/core/services/backup_service.dart';
import 'package:shiji/core/services/csv_export.dart';
import 'package:shiji/core/services/day_boundary.dart';
import 'package:shiji/core/services/goal_linker.dart';
import 'package:shiji/features/cloud/recovery_store.dart';

import 'support/helpers.dart';

void main() {
  var now = DateTime.utc(2026, 10, 6, 4); // 12:00 Taipei
  DateTime clock() => now;
  setUp(() => now = DateTime.utc(2026, 10, 6, 4));

  Future<AppState> seeded({MemoryRecoveryStore? recovery}) async {
    final s = await openState(now: clock, recovery: recovery);
    await s.saveSettings(s.settings); // first run persists its defaults
    await s.saveProfile(name: '小明', heightCm: 175);
    await s.addMetric(measuredAt: now, weightKg: 70.5, bodyFatPct: 21);
    await s.addEntry(
      s.newEntry(
        day: s.today,
        meal: MealType.lunch,
        name: '雞胸肉',
        amount: 100,
        unit: 'g',
        nutrition: const Nutrition(calories: 165, protein: 31, fat: 3.6, carbs: 0),
      ),
    );
    final a = await s.recordAnalysis(
      kind: AiKind.foodText,
      provider: 'test',
      model: 'm',
      inputText: '便當',
      resultJson: '{}',
    );
    await s.resolveAnalysis(a, AiStatus.discarded);
    return s;
  }

  group('SQLite repositories', () {
    test('schema uses UUID text keys and sync columns, no autoincrement', () async {
      final store = await openMemoryStore();
      final tables = await store.db.rawQuery(
        "SELECT name, sql FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      );
      expect(tables.map((t) => t['name']).toSet(), Tables.all.toSet());
      for (final t in tables) {
        final sql = t['sql'] as String;
        expect(sql, contains('id TEXT PRIMARY KEY'));
        expect(sql.toUpperCase(), isNot(contains('AUTOINCREMENT')));
        for (final col in ['created_at', 'updated_at', 'deleted_at', 'sync_version']) {
          expect(sql, contains(col), reason: '${t['name']}.$col');
        }
      }
    });

    test('food entry create / update / soft delete', () async {
      final s = await openState(now: clock);
      await s.addEntry(
        s.newEntry(
          day: s.today,
          meal: MealType.breakfast,
          name: '燕麥',
          amount: 50,
          unit: 'g',
          nutrition: const Nutrition(calories: 190, protein: 6.5, fat: 3.5, carbs: 33),
        ),
      );
      var e = s.entries.single;
      expect(RowReader.isUuid(e.id), isTrue);
      expect(e.meta.syncVersion, 0);

      now = now.add(const Duration(minutes: 5));
      await s.updateEntry(e.copyWith(amount: 60, name: '燕麥片'));
      e = s.entries.single;
      expect((e.name, e.amount), ('燕麥片', 60));
      expect(e.meta.syncVersion, 1);
      expect(e.meta.updatedAt.isAfter(e.meta.createdAt), isTrue);

      await s.deleteEntry(e.id);
      expect(s.entries, isEmpty);
      // Tombstone stays for future sync.
      final raw = await (s.store as SqliteStore).db.query(Tables.foodEntries);
      expect(raw.single['deleted_at'], isNotNull);
      expect(raw.single['sync_version'], 2);
    });

    test('body metric CRUD and same-day averaging through AppState', () async {
      final s = await openState(now: clock);
      await s.addMetric(measuredAt: now, weightKg: 70, bodyFatPct: 20);
      await s.addMetric(
        measuredAt: now.add(const Duration(hours: 2)),
        weightKg: 71,
      );
      await s.saveProfile(name: '', heightCm: 175);
      expect(s.body.todayWeight!.value, 70.5);
      expect(s.body.todayWeight!.samples, 2);
      expect(s.body.weightAvg(7).average, 70.5);
      expect(s.body.bmi, closeTo(70.5 / (1.75 * 1.75), 1e-9));
      expect(s.body.fatMass, closeTo(70.5 * 0.20, 1e-9));

      final m = s.metrics.first;
      await s.updateMetric(m.copyWith(weightKg: () => 69, bodyFatPct: () => null));
      expect(s.metrics.first.weightKg, 69);
      expect(s.metrics.first.bodyFatPct, isNull);
      await s.deleteMetric(s.metrics.last.id);
      expect(s.metrics.length, 1);
      expect(s.body.todayWeight!.value, 69);
    });

    test('presets learn from entries and sort by usage then recency', () async {
      final s = await openState(now: clock);
      Future<void> eat(String name) => s.addEntry(
        s.newEntry(
          day: s.today,
          meal: MealType.lunch,
          name: name,
          amount: 100,
          unit: 'g',
          nutrition: const Nutrition(calories: 100, protein: 10, fat: 2, carbs: 5),
        ),
      );
      await eat('雞胸肉');
      now = now.add(const Duration(minutes: 1));
      await eat('白飯');
      now = now.add(const Duration(minutes: 1));
      await eat('地瓜');
      now = now.add(const Duration(minutes: 1));
      await eat('雞胸肉'); // second use → reuses the preset
      expect(s.presets.map((p) => p.name), ['雞胸肉', '地瓜', '白飯']);
      expect(s.presets.first.usageCount, 2);
      expect(s.entries.last.presetId, s.presets.first.id);
      expect(s.searchPresets('雞胸').single.name, '雞胸肉');
      expect(s.recentFoods().map((e) => e.name), ['雞胸肉', '地瓜', '白飯']);

      await s.savePreset(s.presets.last.copyWith(favorite: true));
      expect(s.searchPresets('', favoritesOnly: true).single.name, '白飯');
      await s.addEntry(
        s.newEntry(
          day: s.today,
          meal: MealType.snack,
          name: '一次性',
          amount: 1,
          unit: '份',
          nutrition: Nutrition.zero,
        ),
        remember: false,
      );
      expect(s.presets.length, 3);
    });

    test('settings persist with full precision and change day boundaries', () async {
      final s = await openState(now: clock);
      final goals = MacroGoals.fromMacros(
        protein: 100,
        fat: 50,
        carbs: 200,
      ).withCalories(2000);
      await s.saveSettings(
        s.settings.copyWith(
          goals: goals,
          dayCutoffMinutes: 240,
          themeMode: AppThemeMode.dark,
        ),
      );
      expect(s.settings.goals.protein, goals.protein);
      expect(s.settings.goals.carbs, goals.carbs);
      expect(s.settings.themeMode, AppThemeMode.dark);
      // 02:00 Taipei on Oct 7 → still log day Oct 6 with a 04:00 cutoff
      now = DateTime.utc(2026, 10, 6, 18);
      expect(s.today, LogDay(2026, 10, 6));
      await s.saveSettings(s.settings.copyWith(dayCutoffMinutes: 0));
      expect(s.today, LogDay(2026, 10, 7));
      // Unchanged keys keep their row id and version.
      final rows = await (s.store as SqliteStore).db.query(
        Tables.settings,
        where: 'key = ?',
        whereArgs: [AppSettings.kTimeZone],
      );
      expect(rows.single['sync_version'], 0);
    });

    test('copy yesterday / last meal / batch insert is atomic', () async {
      final s = await openState(now: clock);
      final yesterday = s.today.addDays(-1);
      for (final (name, meal, hour) in [
        ('蛋餅', MealType.breakfast, 8),
        ('便當', MealType.dinner, 19),
        ('湯', MealType.dinner, 19),
      ]) {
        await s.addEntry(
          s.newEntry(
            day: yesterday,
            meal: meal,
            name: name,
            amount: 1,
            unit: '份',
            nutrition: const Nutrition(calories: 300, protein: 10, fat: 10, carbs: 40),
            eatenAt: s.clock.instantForLogDay(yesterday, hour, 0),
          ),
        );
      }
      expect(s.previousDayEntries(s.today).length, 3);
      final lastMeal = s.lastMealBefore(now);
      expect(lastMeal.map((e) => e.name), ['便當', '湯']);

      final n = await s.copyEntries(lastMeal, s.today, meal: MealType.lunch);
      expect(n, 2);
      final today = s.entriesOn(s.today);
      expect(today.map((e) => e.name), ['便當', '湯']);
      expect(today.every((e) => e.meal == MealType.lunch), isTrue);
      expect(today.map((e) => e.id).toSet().intersection(lastMeal.map((e) => e.id).toSet()), isEmpty);
      expect(s.summaryOn(s.today).total.calories, 600);

      // A failing row rolls the whole batch back.
      final dup = today.first;
      await expectLater(
        s.store.foodEntries.insertAll([
          food(now, 'new', 1),
          dup, // primary-key conflict
        ]),
        throwsA(anything),
      );
      expect((await s.store.foodEntries.all()).length, 5);
    });

    test('data survives closing and reopening the database file', () async {
      final dir = await Directory.systemTemp.createTemp('shiji_test_');
      final path = '${dir.path}/t.db';
      var store = await _fileStore(path);
      await store.foodEntries.upsert(food(now, '持久', 123));
      await store.close();
      store = await _fileStore(path);
      expect((await store.foodEntries.all()).single.name, '持久');
      await store.close();
      await dir.delete(recursive: true);
    });
  });

  group('JSON backup / restore', () {
    test('round trip restores all six tables with UUIDs intact', () async {
      final a = await seeded();
      await a.deleteEntry(
        (await _addExtra(a)).id,
      ); // leaves a tombstone that must also survive
      final bytes = await a.backup.exportBytes();
      final doc = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      expect(doc['format'], BackupService.format);
      expect((doc['tables'] as Map).keys.toSet(), Tables.all.toSet());
      expect(utf8.decode(bytes), isNot(contains('token')));

      final rec = MemoryRecoveryStore();
      final b = await openState(now: clock, recovery: rec, zone: 'UTC');
      await b.addMetric(measuredAt: now, weightKg: 99);
      final bundle = BackupService.parse(bytes);
      expect(bundle.counts[Tables.foodEntries], 1);
      await b.restoreBackup(bundle);

      expect(rec.copies.length, 1, reason: 'recovery copy written first');
      expect(b.profile.id, a.profile.id);
      expect(b.profile.heightCm, 175);
      expect(b.metrics.single.id, a.metrics.single.id);
      expect(b.metrics.single.weightKg, 70.5);
      expect(b.entries.single.id, a.entries.single.id);
      expect(b.presets.single.id, a.presets.single.id);
      expect(b.analyses.single.status, AiStatus.discarded);
      expect(b.settings.timeZone, 'Asia/Taipei');
      expect(await b.store.exportRows(), await a.store.exportRows());

      // The recovery copy brings the pre-restore data back.
      await b.restoreBackup(BackupService.parse(rec.copies.single));
      expect(b.metrics.single.weightKg, 99);
    });

    test('damaged or foreign files are rejected before touching data', () async {
      final a = await seeded();
      final good = jsonDecode(utf8.decode(await a.backup.exportBytes())) as Map<String, Object?>;
      Map<String, Object?> copy() => jsonDecode(jsonEncode(good)) as Map<String, Object?>;
      List<int> enc(Object? o) => utf8.encode(jsonEncode(o));
      List rows(Map<String, Object?> d, String t) => (d['tables'] as Map)[t] as List;

      expect(() => BackupService.parse(utf8.encode('not json')), throwsA(isA<BackupException>()));
      expect(() => BackupService.parse(enc({'format': 'other'})), throwsA(isA<BackupException>()));
      expect(() => BackupService.parse(enc(copy()..['schemaVersion'] = 99)), throwsA(isA<BackupException>()));

      final missing = copy();
      (missing['tables'] as Map).remove(Tables.foodPresets);
      expect(() => BackupService.parse(enc(missing)), throwsA(isA<BackupException>()));

      final badId = copy();
      (rows(badId, Tables.foodEntries).first as Map)['id'] = '123';
      expect(() => BackupService.parse(enc(badId)), throwsA(isA<BackupException>()));

      final badNumber = copy();
      (rows(badNumber, Tables.bodyMetrics).first as Map)['weight_kg'] = -5;
      expect(() => BackupService.parse(enc(badNumber)), throwsA(isA<BackupException>()));

      final dangling = copy();
      (rows(dangling, Tables.foodEntries).first as Map)['preset_id'] =
          '00000000-0000-4000-8000-000000000000';
      expect(() => BackupService.parse(enc(dangling)), throwsA(isA<BackupException>()));

      final dupe = copy();
      rows(dupe, Tables.bodyMetrics).add(rows(dupe, Tables.bodyMetrics).first);
      expect(() => BackupService.parse(enc(dupe)), throwsA(isA<BackupException>()));

      final badZone = copy();
      for (final r in rows(badZone, Tables.settings)) {
        if ((r as Map)['key'] == AppSettings.kTimeZone) r['value'] = 'Mars/Base';
      }
      expect(() => BackupService.parse(enc(badZone)), throwsA(isA<BackupException>()));

      // Unknown extra columns are dropped rather than injected into SQL.
      final extra = copy();
      (rows(extra, Tables.foodEntries).first as Map)['evil'] = 'x';
      expect(
        BackupService.parse(enc(extra)).rows[Tables.foodEntries]!.first.containsKey('evil'),
        isFalse,
      );
    });

    test('a 1.0.0 backup (no analysis-source settings) restores into this version', () async {
      final a = await seeded();
      final doc = jsonDecode(utf8.decode(await a.backup.exportBytes())) as Map<String, Object?>;
      final settings = (doc['tables'] as Map)[Tables.settings] as List;
      settings.removeWhere(
        (r) => const {AppSettings.kAiProvider, AppSettings.kClaudeModel}.contains((r as Map)['key']),
      );
      final b = await openState(now: clock);
      await b.saveSettings(
        b.settings.copyWith(aiProvider: AiProviderKind.claude, claudeModel: 'opus'),
      );
      await b.restoreBackup(BackupService.parse(utf8.encode(jsonEncode(doc))));
      expect(b.entries.single.id, a.entries.single.id);
      expect(b.settings.aiProvider, AiProviderKind.chatgpt, reason: 'defaults when the backup has no choice');
      // And the choice travels with a current backup.
      await b.saveSettings(b.settings.copyWith(aiProvider: AiProviderKind.claude, claudeModel: 'haiku'));
      final c = await openState(now: clock);
      await c.restoreBackup(BackupService.parse(await b.backup.exportBytes()));
      expect((c.settings.aiProvider, c.settings.claudeModel), (AiProviderKind.claude, 'haiku'));
      // A record keeps the source that produced it.
      final rec = await c.recordAnalysis(
        kind: AiKind.foodPhoto,
        provider: AiProviderKind.claude.providerId,
        model: 'claude-sonnet-5-5',
        inputText: '',
        resultJson: '{}',
      );
      final back = BackupService.parse(await c.backup.exportBytes());
      final row = back.rows[Tables.aiAnalyses]!.firstWhere((r) => r['id'] == rec.id);
      expect((row['provider'], row['model']), ('claude-subscription', 'claude-sonnet-5-5'));
    });

    test('restore is cancelled when the recovery copy cannot be written', () async {
      final a = await seeded();
      final bundle = BackupService.parse(await a.backup.exportBytes());
      final rec = MemoryRecoveryStore()..failWrites = true;
      final b = await openState(now: clock, recovery: rec);
      await b.addMetric(measuredAt: now, weightKg: 88);
      await expectLater(b.restoreBackup(bundle), throwsA(isA<BackupException>()));
      await b.load();
      expect(b.metrics.single.weightKg, 88, reason: 'local data untouched');
    });

    test('a failing restore rolls back the whole transaction', () async {
      final a = await seeded();
      final rows = await a.store.exportRows();
      // Force a NOT NULL violation in the last table inserted.
      rows[Tables.foodEntries]!.first['name'] = null;
      final b = await openState(now: clock);
      await b.addMetric(measuredAt: now, weightKg: 77);
      await expectLater(b.store.replaceAll(rows), throwsA(anything));
      await b.load();
      expect(b.metrics.single.weightKg, 77);
      expect(b.entries, isEmpty);
    });

    test('file recovery store keeps the newest copies on disk', () async {
      final dir = await Directory.systemTemp.createTemp('shiji_rec_');
      var t = DateTime.utc(2026, 10, 6);
      final store = FileRecoveryStore(dir, clock: () => t, keep: 2);
      expect(await store.latest(), isNull);
      for (var i = 1; i <= 3; i++) {
        t = t.add(const Duration(minutes: 1));
        await store.save(utf8.encode('copy $i'));
      }
      final latest = (await store.latest())!;
      expect(utf8.decode(latest.bytes), 'copy 3');
      expect(latest.savedAt, t);
      expect(dir.listSync().length, 2);
      await dir.delete(recursive: true);
    });
  });

  group('CSV export', () {
    test('BOM, CRLF, quoting, formula guard and log-day column', () async {
      final s = await openState(now: clock);
      await s.saveSettings(s.settings.copyWith(dayCutoffMinutes: 240));
      await s.addEntry(
        s.newEntry(
          day: s.today,
          meal: MealType.snack,
          name: '=SUM(A1) "宵夜", 加蛋',
          amount: 1,
          unit: '份',
          nutrition: const Nutrition(calories: 250.5, protein: 8, fat: 9, carbs: 30),
          eatenAt: DateTime.utc(2026, 10, 6, 18, 30), // 02:30 Taipei Oct 7
        ),
        remember: false,
      );
      final bytes = CsvExport.foodEntries(s.entries, s.clock);
      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      final text = utf8.decode(bytes.sublist(3));
      final lines = text.split('\r\n');
      expect(lines.length, 3);
      expect(lines.last, isEmpty);
      expect(lines[0], startsWith('"紀錄日","當地時間","發生時間UTC"'));
      expect(lines[1], startsWith('"2026-10-06","02:30","2026-10-06T18:30:00.000Z","Asia/Taipei","點心"'));
      expect(lines[1], contains('"\'=SUM(A1) ""宵夜"", 加蛋"'));
      expect(lines[1], contains('"250.5","8","9","30","","",""'));

      await s.addMetric(measuredAt: now, weightKg: 70, bodyFatPct: 20);
      final body = utf8.decode(CsvExport.bodyMetrics(s.metrics, s.clock, 175).sublist(3));
      expect(body, contains('"70","20","22.857142857142858","14","手動"'));
    });
  });
}

Future<SqliteStore> _fileStore(String path) async =>
    SqliteStore(await openFileDatabase(path));

Future<FoodEntry> _addExtra(AppState s) async {
  await s.addEntry(
    s.newEntry(
      day: s.today,
      meal: MealType.snack,
      name: '將被刪除',
      amount: 1,
      unit: '份',
      nutrition: Nutrition.zero,
    ),
    remember: false,
  );
  return s.entries.firstWhere((e) => e.name == '將被刪除');
}
