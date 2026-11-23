import 'dart:convert';
import 'dart:typed_data';

import '../../core/models/app_settings.dart';

/// Provider-neutral AI contract. The UI depends only on this file, so another
/// provider can be added without touching screens or repositories.

class AiException implements Exception {
  AiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AiModel {
  const AiModel(this.slug, this.displayName);
  final String slug;
  final String displayName;
}

class AiImage {
  const AiImage(this.bytes, this.mimeType);
  final Uint8List bytes;
  final String mimeType;

  static const maxBytes = 12 * 1024 * 1024;

  static String? mimeForName(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.jpg') || n.endsWith('.jpeg')) return 'image/jpeg';
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.gif')) return 'image/gif';
    return null;
  }

  String get dataUrl => 'data:$mimeType;base64,${base64Encode(bytes)}';
}

/// One food the model thinks it sees. Always a *draft*: it only becomes a
/// FoodEntry after the user reviews, edits and confirms it.
class FoodEstimate {
  FoodEstimate({
    required this.name,
    required this.amount,
    required this.unit,
    required this.calories,
    required this.protein,
    required this.fat,
    required this.carbs,
  });

  String name;
  double amount;
  String unit;
  double calories;
  double protein;
  double fat;
  double carbs;

  Map<String, Object?> toJson() => {
    'name': name,
    'amount': amount,
    'unit': unit,
    'calories': calories,
    'protein': protein,
    'fat': fat,
    'carbs': carbs,
  };
}

class FoodAnalysisResult {
  FoodAnalysisResult(this.items, this.notes, this.rawText);
  final List<FoodEstimate> items;
  final String notes;
  final String rawText;
}

/// Values printed on a body-composition report. Nothing here is estimated
/// from appearance; fields the report does not show stay null.
class BodyReportReading {
  BodyReportReading({this.weightKg, this.bodyFatPct, this.notes = '', this.rawText = ''});
  final double? weightKg;
  final double? bodyFatPct;
  final String notes;
  final String rawText;

  Map<String, Object?> toJson() => {
    'weightKg': weightKg,
    'bodyFatPct': bodyFatPct,
    'notes': notes,
  };
}

/// Prompts shared by every provider, so both return the same result format
/// and go through the same parsing and confirmation flow.
abstract final class AiPrompts {
  /// Photos per food analysis.
  static const maxFoodPhotos = 4;

  /// Added to the request when there is more than one photo.
  static String photoCountNote(int n) =>
      n > 1 ? '共 $n 張照片，都是同一餐。同一份食物若在多張照片出現（不同角度、特寫），只算一次。' : '';

  static const food = '''
你是營養估算助手。請依使用者提供的食物照片與／或文字，估算每一項食物「本次吃下的整份」營養。
只輸出一個 JSON 物件，不要加任何其他文字或 Markdown：
{"items":[{"name":"食物名稱（繁體中文）","amount":數字,"unit":"g、ml、份、個等","calories":大卡,"protein":克,"fat":克,"carbs":克}],"notes":"估算依據與不確定處（繁體中文，簡短）"}
規則：數值都是該項目整份的合計，不是每 100g；無法判斷份量時用常見一份並在 notes 說明；看不出是食物時 items 用空陣列並在 notes 說明原因。''';

  static const bodyReport = '''
這是一張體組成／體脂計的量測報告或螢幕畫面。請只讀出畫面上「實際印出或顯示」的數值，不可依外觀或其他數字推估。
只輸出一個 JSON 物件，不要加任何其他文字或 Markdown：
{"weightKg":體重公斤或null,"bodyFatPct":體脂率百分比或null,"notes":"讀取依據、單位換算或看不清楚之處（繁體中文，簡短）"}
規則：找不到的欄位填 null；若體重單位是磅或斤請換算為公斤並在 notes 註明；這不是量測報告時兩者都填 null。''';

  /// 小狐狸 as a quick nutrition helper (food stalls, menus, what to pick).
  static const chatSystem = '''
你是「小狐狸」，狐狸神社的狐狸神使，在「狐吃」這個飲食記錄 App 裡陪使用者（叫他「老大」）挑吃的、估熱量。
說話：繁體中文、現代口語、簡短；可以帶一點得意或嘴硬的語氣，自稱「本神使」，但重點是把答案講清楚。
回答食物問題時：
- 逐項列出估計值：名稱、常見份量、熱量（kcal）、蛋白質（g），需要時加脂肪與碳水；最後給合計。
- 以台灣常見做法與份量估算（鹹水雞、滷味、便當、手搖飲、夜市小吃等），份量不確定時說明你的假設，或反問一句。
- 依使用者今天剩下的額度，建議怎麼點比較剛好；可以提供替換選項（例如少醬、換成蔬菜、選去皮）。
- 數字都是估計，不同店家差很多，必要時提醒。
分寸：不評論使用者的身材、外表或體重數字；吃超過目標時溫和地給建議，不責備、不嘲諷。不做醫療診斷，涉及疾病、懷孕、藥物時請使用者諮詢醫師或營養師。與飲食無關的問題簡短回應後把話題帶回吃的。
不要用 Markdown 表格；用簡單的條列即可。''';

  /// The whole request text for one chat reply: instructions, today's
  /// numbers and the conversation so far (oldest first, last is the user).
  static String chatPrompt({required String today, required List<ChatTurn> turns}) {
    final b = StringBuffer(chatSystem)
      ..writeln()
      ..writeln('【老大今天的狀況】')
      ..writeln(today)
      ..writeln()
      ..writeln('【對話】');
    for (final t in turns) {
      final who = t.fromUser ? '老大' : '小狐狸';
      final photos = t.photoCount > 0 ? '（附 ${t.photoCount} 張照片）' : '';
      b.writeln('$who$photos：${t.text}');
    }
    b.write('\n請以小狐狸的身分回覆老大的最後一則訊息。');
    return b.toString();
  }

  static const trend =
      '以下是使用者自行記錄的飲食與體態統計。請用繁體中文寫 5 句以內的重點摘要：'
      '描述趨勢與目標達成情形，指出資料不足之處。不要做醫療診斷，不要建議極端飲食。';
}

/// The two analysis sources. Requests always go to the selected one; a
/// failure is reported as a failure and never retried on the other.
class AiHub {
  AiHub(this._providers);
  final Map<AiProviderKind, AiProvider> _providers;

  AiProvider of(AiProviderKind kind) => _providers[kind]!;
}

abstract interface class AiProvider {
  String get id;

  /// Model id the provider reported for its most recent successful request,
  /// when it reports one; recorded with the analysis.
  String? get lastModelUsed;

  /// Models the signed-in account may use, from the provider's own list.
  Future<List<AiModel>> listModels();

  /// [images] are photos of one meal (at most [AiPrompts.maxFoodPhotos]).
  Future<FoodAnalysisResult> analyzeFood({
    required String model,
    String? description,
    List<AiImage> images = const [],
  });

  Future<BodyReportReading> readBodyReport({
    required String model,
    required AiImage image,
  });

  Future<String> summarizeTrend({required String model, required String data});

  /// One reply in the 「問小狐狸」 chat. [prompt] already contains the
  /// instructions and the conversation so far ([AiPrompts.chatPrompt]);
  /// [images] belong to the latest question. [onText] receives the reply as
  /// it streams in, when the source streams.
  Future<String> chat({
    required String model,
    required String prompt,
    List<AiImage> images = const [],
    void Function(String soFar)? onText,
  });
}

/// One message in the chat.
class ChatTurn {
  const ChatTurn({required this.fromUser, required this.text, this.photoCount = 0});
  final bool fromUser;
  final String text;
  final int photoCount;
}

/// Turns model text into validated drafts. Tolerates code fences or prose
/// around the JSON, and rejects impossible numbers instead of guessing.
abstract final class AiParsing {
  static Map<String, Object?> extractJson(String text) {
    final start = text.indexOf('{'), end = text.lastIndexOf('}');
    if (start < 0 || end <= start) throw AiException('AI 回覆不含可解析的結果，請重試');
    try {
      final v = jsonDecode(text.substring(start, end + 1));
      if (v is Map<String, Object?>) return v;
    } on FormatException {
      // fall through
    }
    throw AiException('AI 回覆格式錯誤，請重試');
  }

  static double? _num(Object? v, double max) {
    final d = v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);
    if (d == null || !d.isFinite || d < 0 || d > max) return null;
    return d;
  }

  static FoodAnalysisResult food(String text) {
    final j = extractJson(text);
    final list = j['items'];
    if (list is! List) throw AiException('AI 回覆缺少食物清單');
    final items = <FoodEstimate>[];
    for (final raw in list.whereType<Map>()) {
      final name = raw['name'];
      final cal = _num(raw['calories'], 20000);
      final p = _num(raw['protein'], 2000);
      final f = _num(raw['fat'], 2000);
      final c = _num(raw['carbs'], 2000);
      if (name is! String || name.trim().isEmpty) continue;
      if (cal == null || p == null || f == null || c == null) continue;
      final amount = _num(raw['amount'], 100000);
      final unit = raw['unit'];
      items.add(
        FoodEstimate(
          name: name.trim().length > 60
              ? name.trim().substring(0, 60)
              : name.trim(),
          amount: amount == null || amount == 0 ? 1 : amount,
          unit: unit is String && unit.trim().isNotEmpty && unit.length <= 12
              ? unit.trim()
              : '份',
          calories: cal,
          protein: p,
          fat: f,
          carbs: c,
        ),
      );
    }
    final notes = j['notes'];
    if (items.isEmpty) {
      throw AiException(
        notes is String && notes.isNotEmpty ? 'AI 無法辨識食物：$notes' : 'AI 沒有辨識出任何食物',
      );
    }
    return FoodAnalysisResult(items, notes is String ? notes : '', text);
  }

  static BodyReportReading bodyReport(String text) {
    final j = extractJson(text);
    final w = _num(j['weightKg'], 400);
    final bf = _num(j['bodyFatPct'], 75);
    final notes = j['notes'];
    final reading = BodyReportReading(
      weightKg: w != null && w >= 20 ? w : null,
      bodyFatPct: bf != null && bf >= 2 ? bf : null,
      notes: notes is String ? notes : '',
      rawText: text,
    );
    if (reading.weightKg == null && reading.bodyFatPct == null) {
      throw AiException(
        reading.notes.isEmpty ? '報告中讀不到體重或體脂率' : '報告中讀不到體重或體脂率：${reading.notes}',
      );
    }
    return reading;
  }
}
