import 'dart:convert';

import 'package:shiji/features/ai/claude/claude_cli.dart';

/// `claude auth status` output captured from Claude Code 2.1.288 on Windows
/// while signed out (directory values shortened).
const realSignedOutStatus =
    '{"loggedIn":false,"authMethod":"none","apiProvider":"firstParty",'
    '"analyticsDisabled":false,"projectsDirectory":"C:\\\\Users\\\\me\\\\.claude\\\\projects",'
    '"configDirectory":"C:\\\\Users\\\\me\\\\.claude"}';

/// `claude -p --output-format stream-json` output captured from Claude Code
/// 2.1.288 while signed out: note subtype "success" together with
/// is_error true, and exit code 1.
const realSignedOutStream =
    '{"type":"system","subtype":"init","apiKeySource":"none","model":"claude-haiku-4-5-20251001","tools":[],"mcp_servers":[],"permissionMode":"dontAsk","claude_code_version":"2.1.288"}\n'
    '{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Not logged in · Please run /login"}]}}\n'
    '{"type":"result","subtype":"success","is_error":true,"result":"Not logged in · Please run /login","num_turns":1,"total_cost_usd":0,"modelUsage":{},"permission_denials":[],"stop_reason":"stop_sequence"}\n';

/// Signed-in status in the documented shape (`authMethod` values are from
/// the CLI reference; the remaining fields are illustrative).
String statusJson(String authMethod) => jsonEncode({
  'loggedIn': true,
  'authMethod': authMethod,
  'apiProvider': 'firstParty',
  'email': 'me@example.com',
  'subscriptionType': 'max',
});

String resultLine(Map<String, Object?> fields) =>
    '${jsonEncode({'type': 'result', ...fields})}\n';

String successStream(
  String text, {
  String model = 'claude-haiku-4-5-20251001',
  String apiKeySource = 'none',
}) =>
    '${jsonEncode({'type': 'system', 'subtype': 'init', 'apiKeySource': apiKeySource, 'model': model, 'tools': <String>[]})}\n'
    '${jsonEncode({
      'type': 'assistant',
      'message': {
        'role': 'assistant',
        'content': [
          {'type': 'text', 'text': text},
        ],
      },
    })}\n'
    '${resultLine({
      'subtype': 'success',
      'is_error': false,
      'result': text,
      'num_turns': 1,
      'modelUsage': {model: <String, Object?>{}},
    })}';

const defaultFoodReply =
    '{"items":[{"name":"雞腿便當","amount":1,"unit":"份","calories":820,"protein":35,"fat":30,"carbs":98}],"notes":"依常見份量"}';

/// 1x1 transparent PNG.
const tinyPng = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x62, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

/// Scripted stand-in for the Claude Code executable.
class FakeClaude {
  String status = realSignedOutStatus;
  String reply = defaultFoodReply;
  bool timeOut = false;
  final List<CliInvocation> invocations = [];

  List<CliInvocation> get prompts =>
      invocations.where((i) => i.arguments.first == '-p').toList();

  Future<CliResult> run(CliInvocation inv) async {
    invocations.add(inv);
    final first = inv.arguments.first;
    if (first == '--version') {
      return const CliResult(exitCode: 0, stdout: '2.1.288 (Claude Code)\n');
    }
    if (first == 'auth') {
      final loggedIn = (jsonDecode(status) as Map)['loggedIn'] == true;
      return CliResult(exitCode: loggedIn ? 0 : 1, stdout: status);
    }
    if (timeOut) return const CliResult(exitCode: -1, stdout: '', timedOut: true);
    final model = inv.arguments.contains('--model')
        ? {
                'haiku': 'claude-haiku-4-5-20251001',
                'sonnet': 'claude-sonnet-5-5',
                'opus': 'claude-opus-5-5',
              }[inv.arguments[inv.arguments.indexOf('--model') + 1]] ??
              inv.arguments[inv.arguments.indexOf('--model') + 1]
        : 'claude-opus-5-5';
    return CliResult(exitCode: 0, stdout: successStream(reply, model: model));
  }
}
