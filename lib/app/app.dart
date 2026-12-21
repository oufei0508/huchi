import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/database/app_database.dart';
import '../core/models/app_settings.dart';
import '../core/repositories/sqlite_store.dart';
import '../core/services/barcode_lookup.dart';
import '../core/services/device_zone.dart';
import '../core/services/file_io.dart';
import '../core/services/reminder_scheduler.dart';
import '../core/services/secret_store.dart';
import '../core/services/update_check.dart';
import '../features/ai/ai_provider.dart';
import '../features/ai/chatgpt_provider.dart';
import '../features/ai/claude/claude_provider.dart';
import '../features/auth/chatgpt_auth.dart';
import '../features/cloud/cloud_sync.dart';
import '../features/cloud/drive_backup_repository.dart';
import '../features/cloud/google_auth.dart';
import '../features/cloud/recovery_store.dart';
import 'app_info.dart';
import 'app_state.dart';
import 'shell.dart';
import 'theme.dart';
import 'view_state.dart';

/// Everything the widget tree needs, wired once at start-up. Tests build the
/// same object with in-memory / fake parts.
class AppDependencies {
  AppDependencies({
    required this.state,
    required this.recovery,
    required this.chatGptAuth,
    required this.claude,
    required this.aiHub,
    required this.googleAuth,
    required this.cloud,
    required this.fileIo,
    BarcodeLookup? barcodeLookup,
    ReminderScheduler? reminderScheduler,
    this.updateClient,
  }) : barcodeLookup = barcodeLookup ?? BarcodeLookup(),
       reminderScheduler = reminderScheduler ?? LocalNotificationScheduler();

  final AppState state;
  final RecoveryStore recovery;
  final ChatGptAuth chatGptAuth;
  final ClaudeConnection claude;
  final AiHub aiHub;
  final GoogleAuth googleAuth;
  final CloudBackupRepository cloud;
  final FileIo fileIo;
  final BarcodeLookup barcodeLookup;
  final ReminderScheduler reminderScheduler;

  /// Network used by the version check; null = the real one.
  final http.Client? updateClient;

  static Future<bool> _openBrowser(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);

  /// Production wiring. Start-up reads only local storage and never waits for
  /// the network; the one request made without asking is the version check
  /// (can be switched off, sends nothing about the user).
  static Future<AppDependencies> create() async {
    final dir = await AppDatabase.dataDirectory();
    final store = SqliteStore(await AppDatabase.open());
    final recovery = FileRecoveryStore(Directory(p.join(dir.path, 'recovery')));
    final secrets = PlatformSecretStore();
    final state = AppState(
      store: store,
      recovery: recovery,
      deviceTimeZone: guessDeviceTimeZone(),
    );
    await state.load();
    // Persist first-run defaults so the chosen zone is stable from now on.
    await store.settings.save(state.settings);

    final chatGpt = ChatGptAuth(
      secrets: secrets,
      launchBrowser: _openBrowser,
      returnLink: Platform.isAndroid || Platform.isIOS
          ? AppInfo.returnLink
          : null,
    );
    final GoogleAuth google = Platform.isAndroid
        ? AndroidGoogleAuth(secrets)
        : DesktopGoogleAuth(secrets, launchBrowser: _openBrowser);
    // Claude Code keeps its own sign-in; the app only stores an optional
    // path to the executable. Nothing is started until Claude is selected.
    final claude = ClaudeConnection(
      secrets: secrets,
      workDirectory: p.join(dir.path, 'claude-work'),
    );
    // Stored credentials are optional; a failure here must not block the app.
    try {
      await chatGpt.restore();
      await google.restore();
      await claude.restore();
    } catch (_) {}

    return AppDependencies(
      state: state,
      recovery: recovery,
      chatGptAuth: chatGpt,
      claude: claude,
      aiHub: AiHub({
        AiProviderKind.chatgpt: ChatGptProvider(chatGpt),
        AiProviderKind.claude: ClaudeSubscriptionProvider(claude),
      }),
      googleAuth: google,
      cloud: DriveBackupRepository(google.accessToken),
      fileIo: const SystemFileIo(),
    );
  }
}

class ShijiApp extends StatelessWidget {
  const ShijiApp(this.deps, {super.key});
  final AppDependencies deps;

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: deps.state),
      ChangeNotifierProvider(create: (_) => ViewState()),
      ChangeNotifierProvider.value(value: deps.chatGptAuth),
      ChangeNotifierProvider<GoogleAuth>.value(value: deps.googleAuth),
      ChangeNotifierProvider.value(value: deps.claude),
      Provider<AiHub>.value(value: deps.aiHub),
      Provider<CloudBackupRepository>.value(value: deps.cloud),
      ChangeNotifierProvider(
        create: (_) => CloudSync(
          state: deps.state,
          auth: deps.googleAuth,
          repo: deps.cloud,
        )..restore(),
      ),
      Provider<RecoveryStore>.value(value: deps.recovery),
      Provider<FileIo>.value(value: deps.fileIo),
      Provider<BarcodeLookup>.value(value: deps.barcodeLookup),
      ChangeNotifierProvider(
        create: (_) => ReminderService(state: deps.state, scheduler: deps.reminderScheduler)..start(),
        lazy: false,
      ),
      ChangeNotifierProvider(
        create: (_) => UpdateCheck(state: deps.state, client: deps.updateClient)..start(),
        lazy: false,
      ),
    ],
    child: Builder(
      builder: (context) {
        final mode = context.select<AppState, AppThemeMode>(
          (s) => s.settings.themeMode,
        );
        return MaterialApp(
          title: AppInfo.name,
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: switch (mode) {
            AppThemeMode.system => ThemeMode.system,
            AppThemeMode.light => ThemeMode.light,
            AppThemeMode.dark => ThemeMode.dark,
          },
          locale: const Locale('zh', 'TW'),
          supportedLocales: const [Locale('zh', 'TW')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const AppShell(),
        );
      },
    ),
  );
}
