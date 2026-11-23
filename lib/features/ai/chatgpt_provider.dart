import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/models/app_settings.dart';
import '../auth/chatgpt_auth.dart';
import '../auth/oauth_support.dart';
import 'ai_provider.dart';

/// Parses a Server-Sent Events byte stream into (event, data) pairs.
Stream<({String event, String data})> parseSse(Stream<List<int>> bytes) async* {
  var event = '';
  final data = StringBuffer();
  var hasData = false;
  await for (final line
      in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.isEmpty) {
      if (hasData) yield (event: event, data: data.toString());
      event = '';
      data.clear();
      hasData = false;
    } else if (line.startsWith(':')) {
      continue;
    } else if (line.startsWith('event:')) {
      event = line.substring(6).trim();
    } else if (line.startsWith('data:')) {
      if (hasData) data.write('\n');
      data.write(line.substring(5).trimLeft());
      hasData = true;
    }
  }
  if (hasData) yield (event: event, data: data.toString());
}

/// Uses the signed-in user's existing ChatGPT plan through the public
/// Responses API, per OpenAI's "Sign in with ChatGPT" documentation
/// (https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference):
/// `store:false`, `stream:true`, array input, and success only after
/// `response.completed`. No API key is involved and none is requested.
class ChatGptProvider implements AiProvider {
  ChatGptProvider(this.auth, {http.Client? client})
    : _http = client ?? http.Client();

  final AiAuth auth;
  final http.Client _http;

  static const _base = 'https://api.openai.com/v1';

  @override
  String get id => AiProviderKind.chatgpt.providerId;

  /// The Responses stream is not asked for a model id; the selected slug is
  /// what gets recorded.
  @override
  String? get lastModelUsed => null;

  Future<Map<String, String>> _headers() async {
    try {
      return {'Authorization': 'Bearer ${await auth.accessToken()}'};
    } on OAuthException catch (e) {
      throw AiException(e.message);
    }
  }

  static String _errorMessage(int status, String body) {
    String? code, message;
    try {
      final j = jsonDecode(body);
      final err = j is Map ? j['error'] : null;
      if (err is Map) {
        code = err['code'] as String?;
        message = err['message'] as String?;
      }
    } catch (_) {}
    return _describe(code, message, status);
  }

  static String _describe(String? code, String? message, [int? status]) =>
      switch (code) {
        'subscription_sharing_usage_limit_exceeded' =>
          '已達 ChatGPT 方案的使用額度上限，請稍後再試',
        'subscription_sharing_usage_unavailable' => '目前無法取得方案額度資訊，請稍後再試',
        _ when status == 401 => '登入已失效，請重新登入 ChatGPT',
        _ when status == 403 => '此帳號或方案無權使用這項功能（HTTP 403）',
        _ when status == 429 => '請求過於頻繁或額度不足，請稍後再試',
        _ =>
          'AI 服務回報錯誤${status == null ? '' : '（HTTP $status）'}'
              '${message == null ? '' : '：$message'}',
      };

  @override
  Future<List<AiModel>> listModels() async {
    final res = await _http
        .get(Uri.parse('$_base/models'), headers: await _headers())
        .timeout(const Duration(seconds: 30));
    final body = utf8.decode(res.bodyBytes);
    if (res.statusCode != 200) {
      throw AiException(_errorMessage(res.statusCode, body));
    }
    final j = jsonDecode(body);
    final list = j is Map ? j['models'] : null;
    if (list is! List) {
      // Documented shape is {"models":[{slug, display_name, visibility}]}.
      // Tolerate the classic {"data":[{id}]} list as well rather than fail.
      final data = j is Map ? j['data'] : null;
      if (data is! List) throw AiException('模型清單格式不符預期');
      return [
        for (final m in data.whereType<Map>())
          if (m['id'] is String) AiModel(m['id'] as String, m['id'] as String),
      ];
    }
    return [
      for (final m in list.whereType<Map>())
        if (m['visibility'] == 'list' && m['slug'] is String)
          AiModel(
            m['slug'] as String,
            m['display_name'] is String
                ? m['display_name'] as String
                : m['slug'] as String,
          ),
    ];
  }

  /// Sends one Responses request and returns the completed output text.
  Future<String> _respond(
    String model,
    List<Map<String, Object?>> content, {
    void Function(String soFar)? onText,
  }) async {
    if (model.isEmpty) throw AiException('請先在 AI 頁讀取並選擇模型');
    final req = http.Request('POST', Uri.parse('$_base/responses'))
      ..headers.addAll(await _headers())
      ..headers['Content-Type'] = 'application/json'
      ..headers['Accept'] = 'text/event-stream'
      ..body = jsonEncode({
        'model': model,
        'input': [
          {'role': 'user', 'content': content},
        ],
        'store': false,
        'stream': true,
      });
    final http.StreamedResponse res;
    try {
      res = await _http.send(req).timeout(const Duration(seconds: 60));
    } on TimeoutException {
      throw AiException('連線逾時，請檢查網路後重試');
    }
    if (res.statusCode != 200) {
      final body = await res.stream.bytesToString();
      throw AiException(_errorMessage(res.statusCode, body));
    }
    final text = StringBuffer();
    String? finalText;
    var completed = false;
    try {
      await for (final ev in parseSse(
        res.stream,
      ).timeout(const Duration(seconds: 120))) {
        if (ev.data == '[DONE]') break;
        final Object? j;
        try {
          j = jsonDecode(ev.data);
        } on FormatException {
          continue;
        }
        if (j is! Map) continue;
        final type = j['type'] ?? ev.event;
        switch (type) {
          case 'response.output_text.delta':
            if (j['delta'] is String) {
              text.write(j['delta']);
              onText?.call(text.toString());
            }
          case 'response.output_text.done':
            if (j['text'] is String) finalText = j['text'] as String;
          case 'response.completed':
            completed = true;
          case 'response.failed' || 'error':
            final resp = j['response'];
            final err = (resp is Map ? resp['error'] : null) ?? j['error'] ?? j;
            throw AiException(
              _describe(
                err is Map ? err['code'] as String? : null,
                err is Map ? err['message'] as String? : null,
              ),
            );
          case 'response.incomplete':
            throw AiException('AI 回覆不完整，未寫入任何資料，請重試');
        }
        if (completed) break;
      }
    } on TimeoutException {
      throw AiException('AI 回覆中斷，未寫入任何資料，請重試');
    }
    // Only response.completed counts as success.
    if (!completed) throw AiException('連線在完成前中斷，未寫入任何資料，請重試');
    final out = finalText ?? text.toString();
    if (out.trim().isEmpty) throw AiException('AI 沒有回覆內容');
    return out;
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
    final text = await _respond(model, [
      {
        'type': 'input_text',
        'text': [
          AiPrompts.food,
          if (note.isNotEmpty) note,
          if (desc.isNotEmpty) '使用者描述：$desc',
        ].join('\n\n'),
      },
      for (final image in images) {'type': 'input_image', 'image_url': image.dataUrl},
    ]);
    return AiParsing.food(text);
  }

  @override
  Future<BodyReportReading> readBodyReport({
    required String model,
    required AiImage image,
  }) async {
    final text = await _respond(model, [
      {'type': 'input_text', 'text': AiPrompts.bodyReport},
      {'type': 'input_image', 'image_url': image.dataUrl},
    ]);
    return AiParsing.bodyReport(text);
  }

  @override
  Future<String> chat({
    required String model,
    required String prompt,
    List<AiImage> images = const [],
    void Function(String soFar)? onText,
  }) => _respond(model, [
    {'type': 'input_text', 'text': prompt},
    for (final image in images) {'type': 'input_image', 'image_url': image.dataUrl},
  ], onText: onText);

  @override
  Future<String> summarizeTrend({
    required String model,
    required String data,
  }) => _respond(model, [
    {
      'type': 'input_text',
      'text': '${AiPrompts.trend}\n\n$data',
    },
  ]);
}
