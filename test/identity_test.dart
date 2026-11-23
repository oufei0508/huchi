import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shiji/core/database/app_database.dart';
import 'package:shiji/core/services/backup_service.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('huchi_id_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('moving Windows data from the old ClaudeBuild\\Shiji folder', () {
    test('copies database, recovery copies and credentials; skips claude-work', () {
      final legacy = Directory(p.join(tmp.path, 'ClaudeBuild', 'Shiji'))..createSync(recursive: true);
      File(p.join(legacy.path, 'shiji.db')).writeAsStringSync('db');
      File(p.join(legacy.path, 'flutter_secure_storage.dat')).writeAsStringSync('secret');
      Directory(p.join(legacy.path, 'recovery')).createSync();
      File(p.join(legacy.path, 'recovery', 'r1.json')).writeAsStringSync('r');
      Directory(p.join(legacy.path, 'claude-work')).createSync();
      File(p.join(legacy.path, 'claude-work', 'system-prompt.txt')).writeAsStringSync('x');
      final target = Directory(p.join(tmp.path, 'Oufei', 'Huchi'));

      expect(AppDatabase.copyLegacyData(legacy, target), isTrue);
      expect(File(p.join(target.path, 'shiji.db')).readAsStringSync(), 'db');
      expect(File(p.join(target.path, 'flutter_secure_storage.dat')).existsSync(), isTrue);
      expect(File(p.join(target.path, 'recovery', 'r1.json')).existsSync(), isTrue);
      expect(Directory(p.join(target.path, 'claude-work')).existsSync(), isFalse);
      expect(File(p.join(legacy.path, 'shiji.db')).existsSync(), isTrue, reason: 'old folder untouched');
    });

    test('never overwrites data already in the new folder', () {
      final legacy = Directory(p.join(tmp.path, 'old'))..createSync();
      File(p.join(legacy.path, 'shiji.db')).writeAsStringSync('old');
      final target = Directory(p.join(tmp.path, 'new'))..createSync();
      File(p.join(target.path, 'shiji.db')).writeAsStringSync('new');
      expect(AppDatabase.copyLegacyData(legacy, target), isFalse);
      expect(File(p.join(target.path, 'shiji.db')).readAsStringSync(), 'new');
    });

    test('nothing to do without an old database', () {
      expect(
        AppDatabase.copyLegacyData(Directory(p.join(tmp.path, 'none')), Directory(p.join(tmp.path, 'new'))),
        isFalse,
      );
    });
  });

  test('backups from before 1.7.0 can still be restored', () {
    final doc = {
      'format': 'shiji-claude.backup',
      'formatVersion': 1,
      'schemaVersion': 1,
      'exportedAt': '2026-11-01T00:00:00.000Z',
      'tables': <String, Object?>{},
    };
    expect(BackupService.format, 'huchi.backup');
    expect(
      () => BackupService.parse(utf8.encode(jsonEncode(doc))),
      isNot(throwsA(predicate((e) => e is BackupException && e.message.contains('不是狐吃')))),
    );
  });
}
