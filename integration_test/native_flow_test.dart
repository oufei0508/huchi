// Native end-to-end checks. Run on a real target, not the Dart VM:
//
//   flutter test integration_test/native_flow_test.dart -d windows
//   flutter test integration_test/native_flow_test.dart -d <android-device-id>
//
// Uses the platform's real SQLite, real application-support directory and
// real secure storage, but its own temporary database file and uniquely
// named test secrets. No network, no real accounts.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:shiji/app/app.dart';
import 'package:shiji/app/app_state.dart';
import 'package:shiji/core/database/app_database.dart';
import 'package:shiji/core/models/app_settings.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/repositories/sqlite_store.dart';
import 'package:shiji/core/services/backup_service.dart';
import 'package:shiji/core/services/csv_export.dart';
import 'package:shiji/core/services/day_boundary.dart';
import 'package:shiji/core/services/device_zone.dart';
import 'package:shiji/core/services/file_io.dart';
import 'package:shiji/core/services/secret_store.dart';
import 'package:shiji/features/ai/ai_provider.dart';
import 'package:shiji/features/ai/claude/claude_provider.dart';
import 'package:shiji/features/auth/chatgpt_auth.dart';
import 'package:shiji/features/cloud/drive_backup_repository.dart';
import 'package:shiji/features/cloud/google_auth.dart';
import 'package:shiji/features/cloud/recovery_store.dart';

class _NoNetworkAi implements AiProvider {
  @override
  String get id => 'none';
  @override
  String? get lastModelUsed => null;
  Never _no() => throw AiException('integration test must not call the network');
  @override
  Future<List<AiModel>> listModels() async => _no();
  @override
  Future<FoodAnalysisResult> analyzeFood({required String model, String? description, List<AiImage> images = const []}) async => _no();
  @override
  Future<String> chat({required String model, required String prompt, List<AiImage> images = const [], void Function(String soFar)? onText}) async => _no();
  @override
  Future<BodyReportReading> readBodyReport({required String model, required AiImage image}) async => _no();
  @override
  Future<String> summarizeTrend({required String model, required String data}) async => _no();
}

class _NoCloud implements CloudBackupRepository {
  @override
  Future<List<CloudBackupInfo>> list() async => const [];
  @override
  Future<CloudBackupInfo> upload(Uint8List bytes, {required String device}) => throw UnimplementedError();
  @override
  Future<Uint8List> download(CloudBackupInfo info) => throw UnimplementedError();
  @override
  Future<void> delete(CloudBackupInfo info) async {}
}

class _NoFiles implements FileIo {
  @override
  Future<bool> save(String fileName, Uint8List bytes, String mimeType) async => false;
  @override
  Future<PickedFile?> pickJson() async => null;
  @override
  bool get canTakePhoto => false;
  @override
  Future<PickedFile?> pickPhoto({bool camera = false}) async => null;
  @override
  Future<List<PickedFile>> pickPhotos({required int limit}) async => const [];
  @override
  Future<PickedFile?> recoverLostPhoto() async => null;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory work;
  final runId = DateTime.now().microsecondsSinceEpoch;

  setUpAll(() async {
    final support = await AppDatabase.dataDirectory();
    work = Directory(p.join(support.path, 'integration-test-$runId'));
    await work.create(recursive: true);
  });

  tearDownAll(() async {
    if (await work.exists()) await work.delete(recursive: true);
  });

  Future<AppState> open(String name) async {
    final store = SqliteStore(
      await AppDatabase.open(path: p.join(work.path, name), singleInstance: false),
    );
    final state = AppState(
      store: store,
      recovery: FileRecoveryStore(Directory(p.join(work.path, 'recovery-$name'))),
      deviceTimeZone: guessDeviceTimeZone(),
    );
    await state.load();
    await store.settings.save(state.settings);
    return state;
  }

  testWidgets('data directory belongs to this build only', (tester) async {
    final dir = (await AppDatabase.dataDirectory()).path.replaceAll('\\', '/');
    if (Platform.isWindows) {
      expect(dir, endsWith('Oufei/Huchi'));
    } else if (Platform.isAndroid) {
      expect(dir, contains('dev.oufei.huchi'));
    }
    expect(dir.toLowerCase(), isNot(contains('nutrilog')));
  });

  testWidgets('secure storage round trip (Credential Manager / Keystore)', (tester) async {
    final secrets = PlatformSecretStore(prefix: 'shiji_claude.itest_$runId.');
    expect(await secrets.read('token'), isNull);
    await secrets.write('token', '機密-secret-✓');
    expect(await secrets.read('token'), '機密-secret-✓');
    await secrets.write('token', 'rotated');
    expect(await secrets.read('token'), 'rotated');
    await secrets.delete('token');
    expect(await secrets.read('token'), isNull);
  });

  testWidgets('native SQLite: CRUD, day boundary, backup, restore, reopen', (tester) async {
    final a = await open('a.db');
    await a.saveSettings(
      a.settings.copyWith(timeZone: 'UTC', dayCutoffMinutes: 240, themeMode: AppThemeMode.dark),
    );
    await a.saveProfile(name: '整合測試', heightCm: 175);
    final day = a.today;
    final yesterday = day.addDays(-1);

    await a.addMetric(measuredAt: a.clock.instantForLogDay(day, 7, 0), weightKg: 70, bodyFatPct: 21);
    await a.addMetric(measuredAt: a.clock.instantForLogDay(day, 7, 5), weightKg: 71);
    await a.addMetric(measuredAt: a.clock.instantForLogDay(yesterday, 7, 0), weightKg: 72);
    expect(a.body.todayWeight!.value, 70.5);
    expect(a.body.weightAvg(7).average, closeTo((70.5 + 72) / 2, 1e-9));
    expect(a.body.bmi, closeTo(70.5 / (1.75 * 1.75), 1e-9));

    await a.addEntry(
      a.newEntry(
        day: yesterday,
        meal: MealType.dinner,
        name: '雞胸肉',
        amount: 100,
        unit: 'g',
        nutrition: const Nutrition(calories: 165, protein: 31, fat: 3.6, carbs: 0),
        // 02:00 after midnight still belongs to "yesterday" with a 04:00 cutoff
        eatenAt: a.clock.instantForLogDay(yesterday, 2, 0),
      ),
    );
    expect(a.entriesOn(yesterday).single.name, '雞胸肉');
    expect(a.entriesOn(day), isEmpty);
    expect(await a.copyEntries(a.previousDayEntries(day), day, meal: MealType.lunch), 1);
    final copied = a.entriesOn(day).single;
    await a.updateEntry(copied.copyWith(amount: 150, nutrition: copied.nutrition.scale(1.5)));
    expect(a.summaryOn(day).total.calories, closeTo(247.5, 1e-9));
    await a.deleteEntry(a.entriesOn(yesterday).single.id);
    expect(a.entries.length, 1);

    final bytes = await a.backup.exportBytes();
    final file = File(p.join(work.path, 'export.json'));
    await file.writeAsBytes(bytes, flush: true);
    final csv = CsvExport.foodEntries(a.entries, a.clock);
    expect(utf8.decode(csv.sublist(3)), contains('雞胸肉'));

    // Restore onto a second database (stands in for the other device).
    final b = await open('b.db');
    await b.addMetric(measuredAt: DateTime.now(), weightKg: 99);
    await b.restoreBackup(BackupService.parse(await file.readAsBytes()));
    expect(b.metrics.map((m) => m.id).toSet(), a.metrics.map((m) => m.id).toSet());
    expect(b.entries.single.id, a.entries.single.id);
    expect(b.settings.dayCutoffMinutes, 240);
    expect(b.settings.themeMode, AppThemeMode.dark);
    expect(b.profile.heightCm, 175);
    expect(await b.store.exportRows(), await a.store.exportRows());

    // The on-disk recovery copy restores what b had before.
    final copy = (await b.recovery.latest())!;
    await b.restoreBackup(BackupService.parse(copy.bytes));
    expect(b.metrics.single.weightKg, 99);

    // Reopen the first file: everything is still there.
    await a.store.close();
    final again = await open('a.db');
    expect(again.entries.single.amount, 150);
    expect(again.metrics.length, 3);
    expect(again.clock.cutoffMinutes, 240);
    expect(again.today, isA<LogDay>());
    await again.store.close();
    await b.store.close();
  });

  // Opt-in: flutter test integration_test/native_flow_test.dart -d windows
  //            --dart-define=SHIJI_CLAUDE_CLI=C:\path\to\claude.exe
  // Runs the real Claude Code binary from inside the real GUI process.
  const realCli = String.fromEnvironment('SHIJI_CLAUDE_CLI');
  testWidgets('real Claude Code binary from the app process', skip: realCli.isEmpty, (tester) async {
    final claude = ClaudeConnection(
      secrets: MemorySecretStore(),
      workDirectory: p.join(work.path, 'claude-real'),
      terminal: (_, _, _) async => fail('must not open a terminal'),
    );
    await tester.runAsync(() => claude.setCustomPath(realCli));
    debugPrint('claude state=${claude.state} version=${claude.version} auth=${claude.auth?.authMethod}');
    expect(claude.version, contains('Claude Code'));
    final provider = ClaudeSubscriptionProvider(claude);
    if (claude.isReady) {
      final r = await tester.runAsync(
        () => provider.analyzeFood(model: 'haiku', description: '一顆水煮蛋'),
      );
      debugPrint('live: ${r!.items.map((i) => '${i.name} ${i.calories}').join(', ')} model=${provider.lastModelUsed}');
      expect(r.items, isNotEmpty);
    } else {
      expect(claude.state, ClaudeState.notLoggedIn);
      Object? error;
      await tester.runAsync(() async {
        try {
          await claude.cli!.prompt(systemPrompt: AiPrompts.food, text: '使用者描述：一顆水煮蛋', model: 'haiku');
        } catch (e) {
          error = e;
        }
      });
      expect(error, isA<AiException>());
      expect('$error', contains('尚未登入'));
    }
  });

  testWidgets('app starts on the native target and records through the UI', (tester) async {
    final state = await open('ui.db');
    final secrets = MemorySecretStore();
    final auth = ChatGptAuth(secrets: secrets, launchBrowser: (_) async => false);
    final google = DesktopGoogleAuth(secrets, launchBrowser: (_) async => false);
    // Real platform detection, but a path that does not exist: no Claude Code
    // process is ever started by this test.
    final claude = ClaudeConnection(
      secrets: secrets,
      workDirectory: p.join(work.path, 'claude-work'),
      fileExists: (_) => false,
    );
    await tester.pumpWidget(
      ShijiApp(
        AppDependencies(
          state: state,
          recovery: state.recovery,
          chatGptAuth: auth,
          claude: claude,
          aiHub: AiHub({
            AiProviderKind.chatgpt: _NoNetworkAi(),
            AiProviderKind.claude: ClaudeSubscriptionProvider(claude),
          }),
          googleAuth: google,
          cloud: _NoCloud(),
          fileIo: _NoFiles(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('狐吃 · 今日'), findsOneWidget);
    expect(find.text('今日攝取'), findsOneWidget);

    await tester.tap(find.text('新增體重').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '體重'), '68.4');
    await tester.tap(find.text('儲存'));
    // Real database I/O: wait (in real time) until the save lands.
    for (var i = 0; i < 100 && state.metrics.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(state.metrics.single.weightKg, 68.4);
    expect(find.textContaining('68.4 kg'), findsWidgets);

    // AI tab is usable offline: it shows sign-in, and nothing was written.
    await tester.tap(find.text('AI').first);
    await tester.pumpAndSettle();
    expect(find.text('Continue with ChatGPT'), findsOneWidget);
    expect(find.text('AI 分析來源'), findsOneWidget);
    expect(state.entries, isEmpty);

    // Claude source on this platform: available on desktop (here: not
    // installed), honestly unsupported on Android / iOS.
    await tester.tap(find.text('Claude 訂閱'));
    for (var i = 0; i < 50 && state.settings.aiProvider != AiProviderKind.claude; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(claude.support.supported, Platform.isWindows || Platform.isMacOS || Platform.isLinux);
    if (claude.support.supported) {
      expect(find.textContaining('找不到 Claude Code'), findsWidgets);
    } else {
      expect(find.textContaining('這個平台尚未支援 Claude 訂閱分析'), findsOneWidget);
      expect(claude.state, ClaudeState.unsupported);
    }
    expect(find.text('Continue with ChatGPT'), findsNothing);
    await state.store.close();
  });
}
