import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../ai_provider.dart';

/// Thin, testable wrapper around the official Claude Code CLI.
///
/// Why a subprocess: Anthropic documents `claude -p` as the way to drive the
/// agent loop from a language other than Python / TypeScript, and that usage
/// draws on the signed-in user's Claude plan. Anthropic's terms do not let
/// an app offer Claude.ai login itself or collect / store / pass on Claude
/// credentials, so this app never reads `.credentials.json` or any token:
/// the user signs in inside Claude Code, and the unmodified binary
/// authenticates itself.
///
/// References (checked 2026-10-06):
///   https://code.claude.com/docs/en/headless
///   https://code.claude.com/docs/en/cli-reference
///   https://code.claude.com/docs/en/authentication
///   https://code.claude.com/docs/en/legal-and-compliance

class CliInvocation {
  const CliInvocation({
    required this.executable,
    required this.arguments,
    required this.environment,
    this.workingDirectory,
    this.stdin,
    this.timeout = const Duration(seconds: 30),
  });

  final String executable;
  final List<String> arguments;

  /// The complete environment of the child (the parent's is not inherited).
  final Map<String, String> environment;
  final String? workingDirectory;
  final String? stdin;
  final Duration timeout;
}

class CliResult {
  const CliResult({
    required this.exitCode,
    required this.stdout,
    this.stderr = '',
    this.timedOut = false,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final bool timedOut;
}

typedef CliRunner = Future<CliResult> Function(CliInvocation invocation);

/// Runs a real process. Output is decoded as UTF-8; on timeout the process
/// is killed and [CliResult.timedOut] is set.
Future<CliResult> runCliProcess(CliInvocation inv) async {
  final process = await Process.start(
    inv.executable,
    inv.arguments,
    environment: inv.environment,
    includeParentEnvironment: false,
    workingDirectory: inv.workingDirectory,
  );
  const decoder = Utf8Decoder(allowMalformed: true);
  final out = process.stdout.transform(decoder).join();
  final err = process.stderr.transform(decoder).join();
  try {
    if (inv.stdin != null) process.stdin.add(utf8.encode(inv.stdin!));
    await process.stdin.close();
  } catch (_) {
    // The process may exit before reading stdin (e.g. invalid flag).
  }
  var timedOut = false;
  final code = await process.exitCode.timeout(
    inv.timeout,
    onTimeout: () {
      timedOut = true;
      process.kill();
      return -1;
    },
  );
  Future<String> settle(Future<String> f) =>
      f.timeout(const Duration(seconds: 5), onTimeout: () => '');
  return CliResult(
    exitCode: code,
    stdout: await settle(out),
    stderr: await settle(err),
    timedOut: timedOut,
  );
}

/// Environment for every Claude Code child process.
///
/// Claude Code picks credentials in this order: cloud-provider switches,
/// `ANTHROPIC_AUTH_TOKEN`, `ANTHROPIC_API_KEY` ("in non-interactive mode the
/// key is always used when present"), `apiKeyHelper`, `CLAUDE_CODE_OAUTH_TOKEN`,
/// profiles, and only then the subscription login. To make sure a stray API
/// key can never be billed, every `ANTHROPIC*` and `CLAUDE*` variable is
/// dropped except the few that only choose where Claude Code keeps its own
/// configuration or carry a subscription token the user generated with
/// `claude setup-token`.
Map<String, String> subscriptionSafeEnvironment(Map<String, String> parent) {
  const keep = {
    'CLAUDE_CONFIG_DIR',
    'CLAUDE_CODE_OAUTH_TOKEN',
    'CLAUDE_CODE_GIT_BASH_PATH',
  };
  return {
    for (final e in parent.entries)
      if (keep.contains(e.key.toUpperCase()) ||
          !(e.key.toUpperCase().startsWith('ANTHROPIC') ||
              e.key.toUpperCase().startsWith('CLAUDE')))
        e.key: e.value,
  };
}

/// Finds an installed Claude Code executable in the documented install
/// locations. The app never downloads or bundles the CLI.
abstract final class ClaudeCliLocator {
  static String? locate({
    String? customPath,
    required Map<String, String> environment,
    bool Function(String path)? exists,
    bool? windows,
  }) {
    final has = exists ?? (String path) => File(path).existsSync();
    final isWindows = windows ?? Platform.isWindows;
    final custom = customPath?.trim() ?? '';
    if (custom.isNotEmpty) return has(custom) ? custom : null;

    String? env(String name) {
      for (final e in environment.entries) {
        if (e.key.toUpperCase() == name) return e.value;
      }
      return null;
    }

    final context = isWindows ? p.windows : p.posix;
    final candidates = <String>[];
    final names = isWindows ? const ['claude.exe'] : const ['claude'];
    final home = env(isWindows ? 'USERPROFILE' : 'HOME');
    // Native installer (recommended install method).
    if (home != null) {
      for (final n in names) {
        candidates.add(context.join(home, '.local', 'bin', n));
      }
    }
    if (isWindows) {
      final local = env('LOCALAPPDATA'), roaming = env('APPDATA');
      // winget install Anthropic.ClaudeCode
      if (local != null) {
        candidates.add(
          context.join(local, 'Microsoft', 'WinGet', 'Links', 'claude.exe'),
        );
      }
      // npm install -g @anthropic-ai/claude-code (ships the same native binary)
      if (roaming != null) {
        candidates.add(
          context.join(
            roaming, 'npm', 'node_modules', '@anthropic-ai', 'claude-code',
            'bin', 'claude.exe',
          ),
        );
      }
    }
    final path = env('PATH') ?? '';
    for (final dir in path.split(isWindows ? ';' : ':')) {
      if (dir.trim().isEmpty) continue;
      for (final n in names) {
        candidates.add(context.join(dir.trim(), n));
      }
    }
    for (final c in candidates) {
      if (has(c)) return c;
    }
    return null;
  }
}

/// Result of `claude auth status`.
class ClaudeAuthStatus {
  const ClaudeAuthStatus({
    required this.loggedIn,
    required this.authMethod,
    this.email,
    this.subscriptionType,
  });

  factory ClaudeAuthStatus.parse(String stdout) {
    final Object? j;
    try {
      j = jsonDecode(stdout.trim());
    } on FormatException {
      throw AiException('無法解讀 Claude Code 的登入狀態，請更新 Claude Code 後再試');
    }
    if (j is! Map) throw AiException('無法解讀 Claude Code 的登入狀態');
    final method = j['authMethod'];
    return ClaudeAuthStatus(
      loggedIn: j['loggedIn'] == true,
      authMethod: method is String ? method : 'none',
      email: j['email'] is String ? j['email'] as String : null,
      subscriptionType: j['subscriptionType'] is String
          ? j['subscriptionType'] as String
          : null,
    );
  }

  final bool loggedIn;

  /// One of none, claude.ai, oauth_token, api_key, api_key_helper,
  /// third_party (documented values of the `authMethod` field).
  final String authMethod;
  final String? email;
  final String? subscriptionType;

  /// Signed in with a Claude plan: the claude.ai login, or a subscription
  /// token from `claude setup-token`.
  bool get isSubscription =>
      loggedIn && (authMethod == 'claude.ai' || authMethod == 'oauth_token');

  /// Authenticated in a way that is billed separately from the plan.
  bool get billsSeparately =>
      authMethod == 'api_key' ||
      authMethod == 'api_key_helper' ||
      authMethod == 'third_party';

  /// Why this status cannot be used, or null when it can.
  String? get blocker {
    if (isSubscription) return null;
    if (billsSeparately) {
      return 'Claude Code 目前使用的是 API Key 或第三方供應商（$authMethod），那會另外計費。'
          '為避免產生 API 費用，已停止分析。請移除該設定並以 Claude 訂閱帳號登入。';
    }
    if (!loggedIn || authMethod == 'none') {
      return '尚未以 Claude 訂閱帳號登入 Claude Code，請先登入。';
    }
    return 'Claude Code 的登入方式（$authMethod）不是訂閱登入，已停止分析。';
  }
}

class ClaudeRunOutput {
  const ClaudeRunOutput({required this.text, this.model});
  final String text;

  /// Model id the CLI actually used (from its own output).
  final String? model;
}

class ClaudeCli {
  ClaudeCli({
    required this.executable,
    required this.workDirectory,
    required Map<String, String> parentEnvironment,
    CliRunner? runner,
  }) : environment = subscriptionSafeEnvironment(parentEnvironment),
       _run = runner ?? runCliProcess;

  final String executable;

  /// An empty, app-owned folder: no project settings, CLAUDE.md or .mcp.json
  /// can be picked up from it.
  final String workDirectory;
  final Map<String, String> environment;
  final CliRunner _run;

  static final _modelPattern = RegExp(r'^[A-Za-z0-9._\[\]-]{1,80}$');
  static bool isValidModel(String model) => _modelPattern.hasMatch(model);

  /// Raw image bytes Claude accepts once base64-encoded (5 MB encoded).
  static const maxImageBytes = 3600 * 1024;

  CliInvocation _invocation(
    List<String> args, {
    String? stdin,
    Duration timeout = const Duration(seconds: 30),
  }) => CliInvocation(
    executable: executable,
    arguments: args,
    environment: environment,
    workingDirectory: workDirectory,
    stdin: stdin,
    timeout: timeout,
  );

  // Synchronous on purpose: two tiny local operations, and it keeps the
  // whole status check free of real-time waits.
  void _ensureWorkDirectory() =>
      Directory(workDirectory).createSync(recursive: true);

  Future<String> version() async {
    _ensureWorkDirectory();
    final r = await _run(_invocation(['--version']));
    if (r.timedOut || r.exitCode != 0 || r.stdout.trim().isEmpty) {
      throw AiException('無法執行 Claude Code（${p.basename(executable)}），請確認安裝是否完整');
    }
    return r.stdout.trim().split('\n').first.trim();
  }

  /// `claude auth status` prints JSON and exits 1 when not logged in.
  Future<ClaudeAuthStatus> authStatus() async {
    _ensureWorkDirectory();
    final r = await _run(_invocation(['auth', 'status']));
    if (r.timedOut) throw AiException('查詢 Claude Code 登入狀態逾時');
    return ClaudeAuthStatus.parse(r.stdout);
  }

  /// Arguments for one non-interactive, tool-less request.
  ///
  /// * `--bare` is deliberately absent: bare mode never uses the plan login.
  /// * `--safe-mode` keeps authentication but loads no hooks, plugins, MCP
  ///   servers, skills, memory or CLAUDE.md.
  /// * `--tools ""` plus the MCP deny rule leave the model with no tools, so
  ///   it can neither read files nor run commands on this PC.
  List<String> promptArguments({
    required String systemPromptFile,
    String model = '',
  }) => [
    '-p',
    '--output-format', 'stream-json',
    '--verbose',
    '--input-format', 'stream-json',
    '--system-prompt-file', systemPromptFile,
    '--tools', '',
    '--disallowedTools', 'mcp__*',
    '--strict-mcp-config',
    '--safe-mode',
    '--permission-mode', 'dontAsk',
    '--max-turns', '1',
    '--no-session-persistence',
    if (model.isNotEmpty) ...['--model', model],
  ];

  /// One user message in the CLI's stream-json input format.
  static String userMessageLine(String text, List<AiImage> images) =>
      '${jsonEncode({
        'type': 'user',
        'message': {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': text},
            for (final image in images)
              {
                'type': 'image',
                'source': {'type': 'base64', 'media_type': image.mimeType, 'data': base64Encode(image.bytes)},
              },
          ],
        },
      })}\n';

  Future<ClaudeRunOutput> prompt({
    required String systemPrompt,
    required String text,
    List<AiImage> images = const [],
    String model = '',
    Duration timeout = const Duration(minutes: 3),
  }) async {
    if (model.isNotEmpty && !isValidModel(model)) {
      throw AiException('模型名稱含有不允許的字元');
    }
    if (images.any((i) => i.bytes.length > maxImageBytes)) {
      throw AiException('圖片超過 3.5 MB，Claude 無法接受，請先縮小');
    }
    _ensureWorkDirectory();
    // The prompt goes through a file so no quoting can alter it.
    final promptFile = File(p.join(workDirectory, 'system-prompt.txt'));
    promptFile.writeAsStringSync(systemPrompt, flush: true);

    final r = await _run(
      _invocation(
        promptArguments(systemPromptFile: promptFile.path, model: model),
        stdin: userMessageLine(text, images),
        timeout: timeout,
      ),
    );
    if (r.timedOut) throw AiException('Claude 分析逾時，未寫入任何資料，請重試');
    return parseStream(r);
  }

  /// Reads the CLI's newline-delimited JSON. Success requires a `result`
  /// event that is not an error; a failed run reports `is_error: true` even
  /// with `subtype: success` (for example "Not logged in").
  static ClaudeRunOutput parseStream(CliResult r) {
    String? model, apiKeySource;
    Map<Object?, Object?>? result;
    for (final line in const LineSplitter().convert(r.stdout)) {
      if (line.trim().isEmpty) continue;
      final Object? j;
      try {
        j = jsonDecode(line);
      } on FormatException {
        continue;
      }
      if (j is! Map) continue;
      if (j['type'] == 'system' && j['subtype'] == 'init') {
        if (j['model'] is String) model = j['model'] as String;
        if (j['apiKeySource'] is String) {
          apiKeySource = j['apiKeySource'] as String;
        }
      } else if (j['type'] == 'result') {
        result = j;
      }
    }
    // An API key in use means separate billing. The status check before the
    // run should already have stopped this; refuse the output regardless.
    if (const {'user', 'project', 'org', 'temporary'}.contains(apiKeySource)) {
      throw AiException('Claude Code 這次使用了 API Key（$apiKeySource）而不是訂閱登入，結果已捨棄。請移除 API Key 設定。');
    }
    if (result == null) {
      final hint = r.stderr.trim().isEmpty
          ? ''
          : '：${r.stderr.trim().split('\n').first}';
      throw AiException('Claude Code 沒有回傳結果（結束代碼 ${r.exitCode}）$hint');
    }
    final text = result['result'];
    if (result['is_error'] == true || result['subtype'] != 'success') {
      throw AiException(_describeFailure(result, text));
    }
    if (text is! String || text.trim().isEmpty) {
      throw AiException('Claude 沒有回覆內容');
    }
    final usage = result['modelUsage'];
    if (usage is Map && usage.keys.length == 1 && usage.keys.first is String) {
      model = usage.keys.first as String;
    }
    return ClaudeRunOutput(text: text, model: model);
  }

  static String _describeFailure(Map<Object?, Object?> result, Object? text) {
    final message = text is String ? text.trim() : '';
    final lower = message.toLowerCase();
    if (lower.contains('not logged in') || lower.contains('/login')) {
      return '尚未登入 Claude Code，或登入已過期。請重新登入後再試。';
    }
    if (lower.contains('usage limit') ||
        lower.contains('rate limit') ||
        lower.contains('limit reached')) {
      return '已達 Claude 方案的使用額度上限：$message';
    }
    if (lower.contains('issue with the selected model')) {
      return '此帳號無法使用所選的模型，請改選其他模型。';
    }
    final subtype = result['subtype'];
    return 'Claude 分析失敗'
        '${subtype is String && subtype != 'success' ? '（$subtype）' : ''}'
        '${message.isEmpty ? '' : '：$message'}';
  }
}
