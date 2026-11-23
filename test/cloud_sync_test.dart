import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/services/secret_store.dart';
import 'package:shiji/features/cloud/cloud_sync.dart';
import 'package:shiji/features/cloud/drive_backup_repository.dart';
import 'package:shiji/features/cloud/google_auth.dart';

import 'support/helpers.dart';

class _Auth extends GoogleAuth {
  _Auth(super.secrets);
  @override
  bool get isConfigured => true;
  @override
  bool get hasBuiltInConfig => true;
  @override
  Future<void> signIn() async => accountEmail = 'me@example.com';
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 't';
  @override
  Future<void> signOut() async => accountEmail = null;
}

class _Drive implements CloudBackupRepository {
  final List<CloudBackupInfo> files = [];
  final List<String> deleted = [];
  Object? failWith;
  var _n = 0;

  @override
  Future<List<CloudBackupInfo>> list() async =>
      files.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<CloudBackupInfo> upload(Uint8List bytes, {required String device}) async {
    if (failWith != null) throw failWith!;
    _n++;
    final info = CloudBackupInfo(
      id: 'f$_n',
      name: 'huchi-$_n.json',
      size: bytes.length,
      createdAt: DateTime.utc(2026, 11, 24).add(Duration(minutes: _n)),
      sha256: 'x',
      device: device,
    );
    files.add(info);
    return info;
  }

  @override
  Future<Uint8List> download(CloudBackupInfo info) => throw UnimplementedError();

  @override
  Future<void> delete(CloudBackupInfo info) async {
    deleted.add(info.id);
    files.removeWhere((f) => f.id == info.id);
  }
}

void main() {
  final now = DateTime.utc(2026, 11, 24, 4);

  Future<(CloudSync, _Drive, _Auth)> setup({int keep = 10}) async {
    final state = await openState(now: () => now);
    final secrets = MemorySecretStore();
    final auth = _Auth(secrets);
    await auth.signIn();
    final drive = _Drive();
    final sync = CloudSync(
      state: state,
      auth: auth,
      repo: drive,
      debounce: Duration.zero,
      keep: keep,
      device: 'test',
      clock: () => now,
    );
    await sync.restore();
    return (sync, drive, auth);
  }

  Future<void> addFood(CloudSync sync, String name) => sync.state.addEntry(
    sync.state.newEntry(
      day: sync.state.today,
      meal: MealType.lunch,
      name: name,
      amount: 1,
      unit: '份',
      nutrition: const Nutrition(calories: 100, protein: 1, fat: 1, carbs: 1),
    ),
  );

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));

  test('turning it on uploads once; unchanged data is not uploaded again', () async {
    final (sync, drive, _) = await setup();
    await sync.setEnabled(true);
    expect(drive.files, hasLength(1));
    expect(sync.lastSuccess, now);
    expect(await sync.syncNow(), isTrue);
    expect(drive.files, hasLength(1), reason: 'same content, nothing to upload');
  });

  test('a change to the records uploads automatically', () async {
    final (sync, drive, _) = await setup();
    await sync.setEnabled(true);
    await addFood(sync, '雞腿便當');
    await settle();
    expect(drive.files, hasLength(2));
    expect(sync.lastError, isNull);
  });

  test('switched off: changes are not uploaded', () async {
    final (sync, drive, _) = await setup();
    await addFood(sync, '雞腿便當');
    await settle();
    expect(drive.files, isEmpty);
  });

  test('a failure is shown, and retry clears it', () async {
    final (sync, drive, _) = await setup();
    drive.failWith = const SocketException("Failed host lookup: 'www.googleapis.com'");
    await sync.setEnabled(true);
    expect(sync.lastError, contains('無法連線'));
    drive.failWith = null;
    expect(await sync.syncNow(force: true), isTrue);
    expect(sync.lastError, isNull);
    expect(drive.files, hasLength(1));
  });

  test('only the newest backups are kept', () async {
    final (sync, drive, _) = await setup(keep: 3);
    await sync.setEnabled(true);
    for (var i = 0; i < 4; i++) {
      await sync.syncNow(force: true);
    }
    expect(drive.files, hasLength(3));
    expect(drive.deleted, ['f1', 'f2'], reason: 'oldest go first');
  });

  test('signed out: nothing is uploaded and the reason is shown', () async {
    final (sync, drive, auth) = await setup();
    await auth.signOut();
    expect(await sync.syncNow(), isFalse);
    expect(sync.lastError, '尚未登入 Google');
    expect(drive.files, isEmpty);
  });

  test('the switch and last sync survive a restart', () async {
    final (sync, _, auth) = await setup();
    await sync.setEnabled(true);
    final again = CloudSync(state: sync.state, auth: auth, repo: _Drive(), device: 'test');
    await again.restore();
    expect(again.enabled, isTrue);
    expect(again.lastSuccess, now);
  });
}
