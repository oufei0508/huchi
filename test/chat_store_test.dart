import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shiji/core/database/app_database.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/services/backup_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/helpers.dart';

void main() {
  final now = DateTime.utc(2026, 11, 24, 4);

  test('each question and answer is saved under its day; days list counts and size', () async {
    var t = now;
    final s = await openState(now: () => t);
    Future<void> ask(String day, String q, String a, {int photos = 0}) async {
      t = t.add(const Duration(minutes: 1));
      await s.saveChatExchange(day: day, question: q, photoCount: photos, answer: a, provider: 'p');
    }

    await ask('2026-11-23', '滷味豆干多少？', '約 80 kcal');
    await ask('2026-11-24', '鹹水雞雞腿？', '約 250 kcal', photos: 1);
    await ask('2026-11-24', '米血呢？', '約 180 kcal');

    final today = await s.chatOn('2026-11-24');
    expect([for (final m in today) m.text], ['鹹水雞雞腿？', '約 250 kcal', '米血呢？', '約 180 kcal']);
    expect(today.first.fromUser, isTrue);
    expect(today.first.photoCount, 1, reason: 'only the count is kept, never the photo');

    final days = await s.chatDays();
    expect([for (final d in days) d.day], ['2026-11-24', '2026-11-23'], reason: 'newest first');
    expect(days.first.count, 4);
    expect(days.first.bytes, utf8.encode('鹹水雞雞腿？約 250 kcal米血呢？約 180 kcal').length);
  });

  test('deleting a day removes its rows for good', () async {
    final s = await openState(now: () => now);
    await s.saveChatExchange(day: '2026-11-24', question: 'q', photoCount: 0, answer: 'a', provider: 'p');
    await s.saveChatExchange(day: '2026-11-23', question: 'q', photoCount: 0, answer: 'a', provider: 'p');
    await s.deleteChatDay('2026-11-24');
    expect(await s.chatOn('2026-11-24'), isEmpty);
    final rows = await s.store.exportRows();
    expect(rows[Tables.chatMessages], hasLength(2), reason: 'no tombstones left behind');
    await s.deleteAllChats();
    expect((await s.store.exportRows())[Tables.chatMessages], isEmpty);
  });

  test('chats are in the backup, and backups from before chats still restore', () async {
    final a = await openState(now: () => now);
    await a.saveChatExchange(day: '2026-11-24', question: '鹹水雞？', photoCount: 0, answer: '約 250 kcal', provider: 'p');
    final bytes = await a.backup.exportBytes();
    final bundle = BackupService.parse(bytes);
    expect(bundle.counts[Tables.chatMessages], 2);
    expect(bundle.summary, contains('聊天紀錄 2 筆'));

    final b = await openState(now: () => now);
    await b.restoreBackup(bundle);
    expect([for (final m in await b.chatOn('2026-11-24')) m.text], ['鹹水雞？', '約 250 kcal']);

    // A schema-1 backup has no chat_messages table at all.
    final old = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    (old['tables'] as Map).remove(Tables.chatMessages);
    old['schemaVersion'] = 1;
    final oldBundle = BackupService.parse(utf8.encode(jsonEncode(old)));
    expect(oldBundle.counts[Tables.chatMessages], 0);

    // Damaged chat rows are rejected like any other.
    final bad = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    ((bad['tables'] as Map)[Tables.chatMessages] as List).first['role'] = 'robot';
    expect(() => BackupService.parse(utf8.encode(jsonEncode(bad))), throwsA(isA<BackupException>()));
  });

  test('a database from before chats is upgraded in place', () async {
    sqfliteFfiInit();
    final dir = Directory.systemTemp.createTempSync('huchi_mig_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = p.join(dir.path, 'shiji.db');
    // Build a schema-1 database: every table except the chat ones.
    final v1 = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          for (final sql in AppDatabase.createStatements) {
            if (AppDatabase.chatStatements.contains(sql) || AppDatabase.workoutStatements.contains(sql) || AppDatabase.comboStatements.contains(sql) || sql.contains('barcode)')) continue;
            await db.execute(sql.replaceFirst('    barcode TEXT,\n', ''));
          }
        },
      ),
    );
    await v1.close();

    final db = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: path, singleInstance: false);
    final tables = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='chat_messages'");
    expect(tables, hasLength(1));
    final cols = await db.rawQuery('PRAGMA table_info(food_presets)');
    expect(cols.map((c) => c['name']), contains('barcode'), reason: 'schema 3 adds barcodes');
    final w = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name IN ('workouts','workout_plans')");
    expect(w, hasLength(2), reason: 'schema 4 adds workouts and plans');
    final c = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name = 'meal_combos'");
    expect(c, hasLength(1), reason: 'schema 5 adds meal combos');
    expect(await db.getVersion(), AppDatabase.schemaVersion);
    await db.close();
  });
}
