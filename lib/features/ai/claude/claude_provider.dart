import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../core/models/app_settings.dart';
import '../../../core/services/secret_store.dart';
import '../ai_provider.dart';
import 'claude_cli.dart';

/// Opens a visible terminal running the given Claude Code command, so the
/// user completes sign-in / sign-out in Anthropic's own flow.
typedef TerminalLauncher =
    Future<void> Function(
      String executable,
      List<String> arguments,
      Map<String, String> environment,
    );

Future<void> launchWindowsTerminal(
  String executable,
  List<String> arguments,
  Map<String, String> environment,
) async {
  // `start "<title>" cmd /k <exe> <args>` opens a new console that stays
  // open so the user can read the result.
  await Process.start(
    'cmd.exe',
    ['/c', 'start', 'Claude Code', 'cmd.exe', '/k', executable, ...arguments],
    environment: environment,
    includeParentEnvironment: false,
    mode: ProcessStartMode.detached,
  );
}

/// Whether the Claude plan path exists on this platform, and if not, why.
class ClaudePlatformSupport {
  const ClaudePlatformSupport.supported() : supported = true, reason = '';
  const ClaudePlatformSupport.unsupported(this.reason) : supported = false;

  factory ClaudePlatformSupport.current() =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux
      ? const ClaudePlatformSupport.supported()
      : const ClaudePlatformSupport.unsupported(mobileReason);

  final bool supported;
  final String reason;

  static const mobileReason =
      '這個平台尚未支援 Claude 訂閱分析。\n'
      '① Claude Code 與 Claude Agent SDK 官方只支援 macOS、Windows、Linux，'
      '無法在 Android／iOS 上執行。\n'
      '② Anthropic 的條款不允許第三方程式自行提供 Claude 帳號登入，或保存、轉手登入憑證；'
      '登入必須在官方的 Claude Code 內完成，所以手機 App 不能直接使用你的訂閱。\n'
      '請在 Windows 版使用 Claude 訂閱，或在這台裝置改用 GPT 訂閱。';
}

enum ClaudeState {
  /// Not checked yet in this session.
  unknown,
  unsupported,
  cliMissing,
  notLoggedIn,

  /// Authenticated with an API key / third-party provider: refused.
  separateBilling,
  ready,
  error,
}

/// What the app knows about the local Claude Code installation. It holds no
/// credentials: sign-in state is whatever `claude auth status` reports.
class ClaudeConnection extends ChangeNotifier {
  ClaudeConnection({
    required this.secrets,
    required this.workDirectory,
    ClaudePlatformSupport? support,
    Map<String, String>? environment,
    this.runner,
    TerminalLauncher? terminal,
    this.fileExists,
  }) : support = support ?? ClaudePlatformSupport.current(),
       _environment = environment ?? Platform.environment,
       _terminal = terminal ?? launchWindowsTerminal {
    if (!this.support.supported) state = ClaudeState.unsupported;
  }

  final SecretStore secrets;
  final String workDirectory;
  final ClaudePlatformSupport support;
  final Map<String, String> _environment;
  /// Process runner / file probe; replaced by fakes in tests.
  final CliRunner? runner;
  final TerminalLauncher _terminal;
  final bool Function(String path)? fileExists;

  /// Device-local setting (a Windows path means nothing on another device),
  /// so it is kept out of the database and of backups.
  static const _kCustomPath = 'claude.cli_path';

  ClaudeState state = ClaudeState.unknown;
  String customPath = '';
  String? executable;
  String? version;
  ClaudeAuthStatus? auth;
  String? problem;
  bool checking = false;

  bool get isReady => state == ClaudeState.ready;

  ClaudeCli? get cli => executable == null
      ? null
      : ClaudeCli(
          executable: executable!,
          workDirectory: workDirectory,
          parentEnvironment: _environment,
          runner: runner,
        );

  /// Loads the saved path only. Starts no process.
  Future<void> restore() async {
    customPath = await secrets.read(_kCustomPath) ?? '';
    notifyListeners();
  }

  Future<void> setCustomPath(String path) async {
    customPath = path.trim();
    if (customPath.isEmpty) {
      await secrets.delete(_kCustomPath);
    } else {
      await secrets.write(_kCustomPath, customPath);
    }
    await refresh();
  }

  /// Locates Claude Code and asks it for its version and sign-in state.
  Future<void> refresh() async {
    if (!support.supported) {
      state = ClaudeState.unsupported;
      notifyListeners();
      return;
    }
    checking = true;
    notifyListeners();
    try {
      executable = ClaudeCliLocator.locate(
        customPath: customPath,
        environment: _environment,
        exists: fileExists,
      );
      version = null;
      auth = null;
      problem = null;
      final c = cli;
      if (c == null) {
        state = ClaudeState.cliMissing;
        problem = customPath.isEmpty
            ? '找不到 Claude Code。請先安裝官方的 Claude Code，或在下方指定 claude.exe 的位置。'
            : '指定的路徑不存在：$customPath';
        return;
      }
      version = await c.version();
      auth = await c.authStatus();
      if (auth!.isSubscription) {
        state = ClaudeState.ready;
      } else if (auth!.billsSeparately) {
        state = ClaudeState.separateBilling;
        problem = auth!.blocker;
      } else {
        state = ClaudeState.notLoggedIn;
        problem = auth!.blocker;
      }
    } on AiException catch (e) {
      state = ClaudeState.error;
      problem = e.message;
    } on ProcessException catch (e) {
      state = ClaudeState.error;
      problem = '無法執行 Claude Code：${e.message}';
    } finally {
      checking = false;
      notifyListeners();
    }
  }

  /// Re-checks sign-in right before a request; throws with the exact reason
  /// when the plan login cannot be used. Never falls back to anything else.
  Future<ClaudeCli> requireReady() async {
    if (!support.supported) throw AiException(support.reason);
    await refresh();
    if (!isReady) {
      throw AiException(problem ?? 'Claude 訂閱目前無法使用');
    }
    return cli!;
  }

  Future<void> _openTerminal(List<String> arguments) async {
    final exe = executable;
    if (exe == null) throw AiException('找不到 Claude Code');
    await _terminal(exe, arguments, subscriptionSafeEnvironment(_environment));
  }

  /// `claude auth login` signs in with a Claude subscription by default
  /// (`--console` would select API billing and is never passed).
  Future<void> openLogin() => _openTerminal(const ['auth', 'login']);

  /// Signs Claude Code itself out for this OS user.
  Future<void> openLogout() => _openTerminal(const ['auth', 'logout']);
}

/// Food / body-report / trend analysis through the user's own Claude plan,
/// by running the official Claude Code CLI on this computer.
class ClaudeSubscriptionProvider implements AiProvider {
  ClaudeSubscriptionProvider(this.connection);

  final ClaudeConnection connection;

  @override
  String get id => AiProviderKind.claude.providerId;

  @override
  String? lastModelUsed;

  /// Claude Code has no per-account model list command; these are the
  /// documented `--model` aliases. An alias the plan cannot use fails with a
  /// clear error on the request.
  static const models = [
    AiModel('', '預設（依 Claude Code 設定）'),
    AiModel('sonnet', 'Sonnet'),
    AiModel('opus', 'Opus'),
    AiModel('haiku', 'Haiku'),
    AiModel('fable', 'Fable'),
  ];

  @override
  Future<List<AiModel>> listModels() async => models;

  Future<String> _ask(
    String model,
    String systemPrompt,
    String text,
    List<AiImage> images,
  ) async {
    final cli = await connection.requireReady();
    final out = await cli.prompt(
      systemPrompt: systemPrompt,
      text: text,
      images: images,
      model: model,
    );
    lastModelUsed = out.model;
    return out.text;
  }

  @override
  Future<FoodAnalysisResult> analyzeFood({
    required String model,
    String? description,
    List<AiImage> images = const [],
  }) async {
    final desc = description?.trim() ?? '';
    if (desc.isEmpty && images.isEmpty) throw AiException('請輸入食物描述或選擇照片');
    final note = AiPrompts.photoCountNote(images.length);
    final text = await _ask(
      model,
      AiPrompts.food,
      [
        desc.isEmpty ? '請估算照片中的食物。' : '使用者描述：$desc',
        if (note.isNotEmpty) note,
      ].join('\n'),
      images,
    );
    return AiParsing.food(text);
  }

  @override
  Future<BodyReportReading> readBodyReport({
    required String model,
    required AiImage image,
  }) async => AiParsing.bodyReport(
    await _ask(model, AiPrompts.bodyReport, '請讀取這張報告。', [image]),
  );

  @override
  Future<String> chat({
    required String model,
    required String prompt,
    List<AiImage> images = const [],
    void Function(String soFar)? onText,
  }) async {
    // Claude Code answers in one piece here; the prompt already carries the
    // persona, so the system prompt only fixes the language.
    final text = await _ask(model, '請用繁體中文回答。', prompt, images);
    onText?.call(text);
    return text;
  }

  @override
  Future<String> summarizeTrend({
    required String model,
    required String data,
  }) => _ask(model, AiPrompts.trend, data, const []);
}
