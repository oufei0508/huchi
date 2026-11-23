import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/core/models/app_settings.dart';
import 'package:shiji/core/services/secret_store.dart';
import 'package:shiji/features/ai/ai_provider.dart';
import 'package:shiji/features/ai/claude/claude_cli.dart';
import 'package:shiji/features/ai/claude/claude_provider.dart';

import 'support/claude_fakes.dart';

void main() {
  late Directory work;
  setUp(() async => work = await Directory.systemTemp.createTemp('shiji_claude_'));
  tearDown(() async => work.delete(recursive: true));

  group('environment: an API key can never be picked up', () {
    test('every ANTHROPIC* / CLAUDE* variable is dropped, plan-only ones kept', () {
      final env = subscriptionSafeEnvironment({
        'PATH': r'C:\Windows',
        'USERPROFILE': r'C:\Users\me',
        'ANTHROPIC_API_KEY': 'sk-ant-should-not-leak',
        'ANTHROPIC_AUTH_TOKEN': 'bearer',
        'ANTHROPIC_BASE_URL': 'https://proxy.example',
        'ANTHROPIC_PROFILE': 'work',
        'CLAUDE_CODE_USE_BEDROCK': '1',
        'CLAUDE_CODE_USE_VERTEX': '1',
        'claude_code_entrypoint': 'desktop', // Windows names are case-insensitive
        'CLAUDECODE': '1',
        'CLAUDE_CODE_SIMPLE': '1', // would force bare mode (no plan login)
        'CLAUDE_CONFIG_DIR': r'C:\Users\me\.claude-personal',
        'CLAUDE_CODE_OAUTH_TOKEN': 'plan-token-from-setup-token',
      });
      expect(env.keys.toSet(), {
        'PATH',
        'USERPROFILE',
        'CLAUDE_CONFIG_DIR',
        'CLAUDE_CODE_OAUTH_TOKEN',
      });
    });
  });

  group('locating Claude Code', () {
    final env = {
      'USERPROFILE': r'C:\Users\me',
      'LOCALAPPDATA': r'C:\Users\me\AppData\Local',
      'APPDATA': r'C:\Users\me\AppData\Roaming',
      'Path': r'C:\Windows;D:\tools',
    };
    String? find(Set<String> existing, {String? custom}) => ClaudeCliLocator.locate(
      customPath: custom,
      environment: env,
      exists: existing.contains,
      windows: true,
    );

    test('documented install locations, in order', () {
      const native = r'C:\Users\me\.local\bin\claude.exe';
      const winget = r'C:\Users\me\AppData\Local\Microsoft\WinGet\Links\claude.exe';
      const onPath = r'D:\tools\claude.exe';
      expect(find({native, winget, onPath}), native);
      expect(find({winget, onPath}), winget);
      expect(find({onPath}), onPath);
      expect(find({}), isNull);
    });

    test('a custom path wins, and a wrong one is not silently replaced', () {
      const native = r'C:\Users\me\.local\bin\claude.exe';
      expect(find({native, r'E:\x\claude.exe'}, custom: r'E:\x\claude.exe'), r'E:\x\claude.exe');
      expect(find({native}, custom: r'E:\missing\claude.exe'), isNull);
    });

    test('posix lookup uses HOME and PATH', () {
      expect(
        ClaudeCliLocator.locate(
          environment: {'HOME': '/home/me', 'PATH': '/usr/bin:/opt/bin'},
          exists: {'/opt/bin/claude'}.contains,
          windows: false,
        ),
        '/opt/bin/claude',
      );
    });
  });

  group('auth status', () {
    test('output captured from the real CLI when signed out', () {
      final s = ClaudeAuthStatus.parse(realSignedOutStatus);
      expect(s.loggedIn, isFalse);
      expect(s.authMethod, 'none');
      expect(s.isSubscription, isFalse);
      expect(s.blocker, contains('尚未'));
    });

    test('plan logins are accepted; API key and third-party are refused', () {
      for (final method in ['claude.ai', 'oauth_token']) {
        final s = ClaudeAuthStatus.parse(statusJson(method));
        expect(s.isSubscription, isTrue, reason: method);
        expect(s.blocker, isNull);
        expect(s.email, 'me@example.com');
      }
      for (final method in ['api_key', 'api_key_helper', 'third_party']) {
        final s = ClaudeAuthStatus.parse(statusJson(method));
        expect(s.isSubscription, isFalse, reason: method);
        expect(s.billsSeparately, isTrue);
        expect(s.blocker, contains('另外計費'));
      }
      // Reports a plan method but not logged in: still not usable.
      expect(ClaudeAuthStatus.parse('{"loggedIn":false,"authMethod":"claude.ai"}').isSubscription, isFalse);
      expect(() => ClaudeAuthStatus.parse('not json'), throwsA(isA<AiException>()));
    });
  });

  group('command line', () {
    ClaudeCli cli(FakeClaude fake, {Map<String, String>? env}) => ClaudeCli(
      executable: r'C:\cc\claude.exe',
      workDirectory: work.path,
      parentEnvironment: env ?? {'PATH': 'x'},
      runner: fake.run,
    );

    test('non-interactive, tool-less, plan-authenticated flags', () {
      final args = cli(FakeClaude()).promptArguments(systemPromptFile: 'p.txt', model: 'sonnet');
      expect(args.first, '-p');
      expect(args, containsAllInOrder(['--output-format', 'stream-json']));
      expect(args, containsAllInOrder(['--input-format', 'stream-json']));
      expect(args, containsAllInOrder(['--system-prompt-file', 'p.txt']));
      expect(args, containsAllInOrder(['--tools', '']), reason: 'no built-in tools');
      expect(args, containsAllInOrder(['--disallowedTools', 'mcp__*']));
      expect(args, containsAllInOrder(['--max-turns', '1']));
      expect(args, containsAllInOrder(['--model', 'sonnet']));
      expect(args, containsAll(['--safe-mode', '--strict-mcp-config', '--no-session-persistence', '--verbose']));
      expect(args, isNot(contains('--bare')), reason: 'bare mode never uses the plan login');
      expect(args, isNot(contains('--dangerously-skip-permissions')));
      expect(cli(FakeClaude()).promptArguments(systemPromptFile: 'p.txt'), isNot(contains('--model')));
    });

    test('request: clean environment, own folder, prompt file, image on stdin', () async {
      final fake = FakeClaude();
      final out = await cli(
        fake,
        env: {'PATH': 'x', 'ANTHROPIC_API_KEY': 'sk-ant-nope', 'CLAUDE_CODE_USE_BEDROCK': '1'},
      ).prompt(
        systemPrompt: '系統提示 "引號" {braces}',
        text: '使用者描述：雞腿便當',
        images: [
          AiImage(Uint8List.fromList([1, 2, 3, 4]), 'image/jpeg'),
          AiImage(Uint8List.fromList([5, 6]), 'image/png'),
        ],
        model: 'haiku',
      );
      expect(out.text, contains('雞腿便當'));
      expect(out.model, 'claude-haiku-4-5-20251001');

      final inv = fake.prompts.single;
      expect(inv.executable, r'C:\cc\claude.exe');
      expect(inv.workingDirectory, work.path);
      expect(inv.environment.keys, ['PATH']);
      expect(inv.arguments.join(' '), isNot(contains('sk-ant')));
      final promptFile = inv.arguments[inv.arguments.indexOf('--system-prompt-file') + 1];
      expect(File(promptFile).readAsStringSync(), '系統提示 "引號" {braces}');
      final msg = jsonDecode(inv.stdin!.trim()) as Map<String, Object?>;
      expect(msg['type'], 'user');
      final content = ((msg['message'] as Map)['content'] as List).cast<Map>();
      expect(content[0], {'type': 'text', 'text': '使用者描述：雞腿便當'});
      expect(content[1]['type'], 'image');
      expect(content[1]['source'], {'type': 'base64', 'media_type': 'image/jpeg', 'data': 'AQIDBA=='});
      expect(content[2]['source'], {'type': 'base64', 'media_type': 'image/png', 'data': 'BQY='});
      expect(content, hasLength(3), reason: 'one text block plus every photo');
      expect(inv.stdin, endsWith('\n'));
    });

    test('bad model names and oversized images never reach the CLI', () async {
      final fake = FakeClaude();
      await expectLater(
        cli(fake).prompt(systemPrompt: 's', text: 't', model: 'sonnet --bare'),
        throwsA(isA<AiException>()),
      );
      await expectLater(
        cli(fake).prompt(
          systemPrompt: 's',
          text: 't',
          images: [AiImage(Uint8List(4), 'image/png'), AiImage(Uint8List(ClaudeCli.maxImageBytes + 1), 'image/png')],
        ),
        throwsA(isA<AiException>()),
      );
      expect(fake.prompts, isEmpty);
      expect(ClaudeCli.isValidModel('sonnet[1m]'), isTrue);
      expect(ClaudeCli.isValidModel('claude-sonnet-5'), isTrue);
    });

    test('a timeout is an error, not a result', () async {
      final fake = FakeClaude()..timeOut = true;
      await expectLater(
        cli(fake).prompt(systemPrompt: 's', text: 't'),
        throwsA(isA<AiException>().having((e) => e.message, 'message', contains('逾時'))),
      );
    });
  });

  group('reading the CLI output', () {
    ClaudeRunOutput parse(String stdout, {int exit = 0}) =>
        ClaudeCli.parseStream(CliResult(exitCode: exit, stdout: stdout));

    test('success: text and the model the CLI actually used', () {
      final out = parse(successStream('{"items":[]}', model: 'claude-sonnet-5'));
      expect(out.text, '{"items":[]}');
      expect(out.model, 'claude-sonnet-5');
    });

    test('real signed-out output: is_error wins over subtype "success"', () {
      expect(
        () => parse(realSignedOutStream, exit: 1),
        throwsA(isA<AiException>().having((e) => e.message, 'message', contains('尚未登入'))),
      );
    });

    test('other failures are reported, never treated as an answer', () {
      expect(() => parse('', exit: 1), throwsA(isA<AiException>()));
      expect(() => parse('garbage\n{"type":"system","subtype":"init"}\n'), throwsA(isA<AiException>()));
      expect(
        () => parse(resultLine({'subtype': 'error_max_turns', 'is_error': true, 'result': ''})),
        throwsA(isA<AiException>().having((e) => e.message, 'message', contains('error_max_turns'))),
      );
      expect(
        () => parse(resultLine({'subtype': 'success', 'is_error': true, 'result': 'Claude usage limit reached. Resets 5pm'})),
        throwsA(isA<AiException>().having((e) => e.message, 'message', contains('額度'))),
      );
      expect(
        () => parse(resultLine({'subtype': 'success', 'is_error': false, 'result': '  '})),
        throwsA(isA<AiException>()),
      );
    });

    test('output produced with an API key is discarded', () {
      expect(
        () => parse(successStream('{"items":[]}', apiKeySource: 'user')),
        throwsA(isA<AiException>().having((e) => e.message, 'message', contains('API Key'))),
      );
    });
  });

  group('connection state and provider', () {
    ClaudeConnection connection(
      FakeClaude fake, {
      MemorySecretStore? secrets,
      ClaudePlatformSupport support = const ClaudePlatformSupport.supported(),
      Set<String>? files,
      List<List<String>>? terminal,
      Map<String, String>? env,
    }) => ClaudeConnection(
      secrets: secrets ?? MemorySecretStore(),
      workDirectory: work.path,
      support: support,
      environment: env ?? {'USERPROFILE': r'C:\Users\me', 'ANTHROPIC_API_KEY': 'sk-ant-nope'},
      runner: fake.run,
      fileExists: (files ?? {r'C:\Users\me\.local\bin\claude.exe'}).contains,
      terminal: (exe, args, environment) async {
        terminal?.add([exe, ...args, 'env:${environment.keys.join(',')}']);
      },
    );

    test('missing, signed out, separately billed, ready', () async {
      final fake = FakeClaude();
      var c = connection(fake, files: {});
      await c.refresh();
      expect(c.state, ClaudeState.cliMissing);
      expect(fake.invocations, isEmpty);

      fake.status = realSignedOutStatus;
      c = connection(fake);
      await c.refresh();
      expect(c.state, ClaudeState.notLoggedIn);
      expect(c.version, '2.1.288 (Claude Code)');

      fake.status = statusJson('api_key');
      await c.refresh();
      expect(c.state, ClaudeState.separateBilling);
      expect(c.problem, contains('另外計費'));

      fake.status = statusJson('claude.ai');
      await c.refresh();
      expect(c.state, ClaudeState.ready);
      expect(c.auth!.subscriptionType, 'max');
      // Every status command ran without the parent's API key.
      expect(fake.invocations.every((i) => !i.environment.containsKey('ANTHROPIC_API_KEY')), isTrue);
    });

    test('analysis through the plan login; model recorded from the CLI', () async {
      final fake = FakeClaude()..status = statusJson('claude.ai');
      final provider = ClaudeSubscriptionProvider(connection(fake));
      expect(provider.id, AiProviderKind.claude.providerId);
      final r = await provider.analyzeFood(model: 'haiku', description: '雞腿便當');
      expect(r.items.single.name, '雞腿便當');
      expect(r.items.single.calories, 820);
      expect(provider.lastModelUsed, 'claude-haiku-4-5-20251001');
      // The status check runs again right before each request.
      expect(fake.invocations.map((i) => i.arguments.first), ['--version', 'auth', '-p']);
      expect(fake.prompts.single.arguments, containsAllInOrder(['--model', 'haiku']));

      fake.reply = '{"weightKg":70.4,"bodyFatPct":21.5,"notes":""}';
      final b = await provider.readBodyReport(model: '', image: AiImage(Uint8List(8), 'image/png'));
      expect((b.weightKg, b.bodyFatPct), (70.4, 21.5));
      expect(fake.prompts.last.arguments, isNot(contains('--model')));
      expect(fake.prompts.last.stdin, contains('"type":"image"'));
    });

    test('signed out or API-key auth: refused before any request is made', () async {
      for (final status in [realSignedOutStatus, statusJson('api_key'), statusJson('third_party')]) {
        final fake = FakeClaude()..status = status;
        final provider = ClaudeSubscriptionProvider(connection(fake));
        await expectLater(
          provider.analyzeFood(model: '', description: '便當'),
          throwsA(isA<AiException>()),
        );
        expect(fake.prompts, isEmpty, reason: 'no claude -p run for $status');
      }
    });

    test('unsupported platform: honest refusal, nothing is started', () async {
      final fake = FakeClaude()..status = statusJson('claude.ai');
      final c = connection(
        fake,
        support: const ClaudePlatformSupport.unsupported(ClaudePlatformSupport.mobileReason),
      );
      expect(c.state, ClaudeState.unsupported);
      await c.refresh();
      expect(c.state, ClaudeState.unsupported);
      await expectLater(
        ClaudeSubscriptionProvider(c).analyzeFood(model: '', description: '便當'),
        throwsA(isA<AiException>().having((e) => e.message, 'message', contains('尚未支援'))),
      );
      expect(fake.invocations, isEmpty);
    });

    test('sign-in and sign-out open Claude Code itself, with a clean environment', () async {
      final fake = FakeClaude()..status = realSignedOutStatus;
      final opened = <List<String>>[];
      final c = connection(fake, terminal: opened);
      await c.refresh();
      await c.openLogin();
      await c.openLogout();
      expect(opened, [
        [r'C:\Users\me\.local\bin\claude.exe', 'auth', 'login', 'env:USERPROFILE'],
        [r'C:\Users\me\.local\bin\claude.exe', 'auth', 'logout', 'env:USERPROFILE'],
      ]);
      expect(opened.first, isNot(contains('--console')), reason: 'never API billing');
    });

    test('custom path is device-local and survives restart', () async {
      final secrets = MemorySecretStore();
      final fake = FakeClaude()..status = statusJson('claude.ai');
      final a = connection(fake, secrets: secrets, files: {r'E:\cc\claude.exe'});
      await a.refresh();
      expect(a.state, ClaudeState.cliMissing);
      await a.setCustomPath(r'E:\cc\claude.exe');
      expect(a.state, ClaudeState.ready);
      final b = connection(fake, secrets: secrets, files: {r'E:\cc\claude.exe'});
      await b.restore();
      expect(b.customPath, r'E:\cc\claude.exe');
      expect(fake.invocations.where((i) => i.executable != r'E:\cc\claude.exe'), isEmpty);
    });
  });

  // Opt-in: drives a real, installed Claude Code binary.
  //   $env:SHIJI_CLAUDE_CLI = 'C:\path\to\claude.exe'; flutter test test/claude_test.dart
  // Signed out, it proves spawning, flags, stdin and parsing end to end
  // without any model usage. Signed in with a plan, it makes ONE small request.
  final realCli = Platform.environment['SHIJI_CLAUDE_CLI'];
  group('real Claude Code binary', skip: realCli == null ? 'set SHIJI_CLAUDE_CLI to run' : null, () {
    test('version, auth status and one request', () async {
      final c = ClaudeConnection(
        secrets: MemorySecretStore(),
        workDirectory: work.path,
        support: const ClaudePlatformSupport.supported(),
        terminal: (_, _, _) async => fail('must not open a terminal'),
      );
      await c.setCustomPath(realCli!);
      // ignore: avoid_print
      print('state=${c.state} version=${c.version} authMethod=${c.auth?.authMethod}');
      expect(c.version, contains('Claude Code'));
      expect(c.auth, isNotNull);
      final provider = ClaudeSubscriptionProvider(c);
      if (c.isReady) {
        final r = await provider.analyzeFood(model: 'haiku', description: '一顆水煮蛋');
        // ignore: avoid_print
        print('live result: ${r.items.map((i) => '${i.name} ${i.calories}kcal').join(', ')} model=${provider.lastModelUsed}');
        expect(r.items, isNotEmpty);
      } else {
        expect(c.state, ClaudeState.notLoggedIn);
        await expectLater(
          provider.analyzeFood(model: 'haiku', description: '一顆水煮蛋'),
          throwsA(isA<AiException>()),
        );
        // Bypass the pre-check to exercise the real `claude -p` command line.
        await expectLater(
          c.cli!.prompt(
            systemPrompt: AiPrompts.food,
            text: '使用者描述：一顆水煮蛋',
            images: [AiImage(Uint8List.fromList(tinyPng), 'image/png')],
            model: 'haiku',
          ),
          throwsA(isA<AiException>().having((e) => e.message, 'message', contains('尚未登入'))),
        );
      }
    });
  });
}
