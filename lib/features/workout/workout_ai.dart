import '../../core/models/workout.dart';
import '../ai/ai_provider.dart';

/// An exercise the user is about to save (from a photo, a plan or typed).
/// Nothing becomes a [Workout] until the user confirms it.
class WorkoutDraft {
  WorkoutDraft({
    required this.name,
    this.kind = WorkoutKind.strength,
    this.durationMin,
    this.distanceKm,
    this.calories,
    this.sets,
    this.reps,
    this.weightKg,
    this.note = '',
    this.include = true,
  });

  factory WorkoutDraft.fromPlan(PlanItem i) => WorkoutDraft(
    name: i.name,
    kind: i.kind,
    durationMin: i.durationMin,
    sets: i.sets,
    reps: i.reps,
    weightKg: i.weightKg,
  );

  String name;
  WorkoutKind kind;
  double? durationMin;
  double? distanceKm;
  double? calories;
  int? sets;
  int? reps;
  double? weightKg;
  String note;
  bool include;

  /// Drops values the chosen kind does not show (they were hidden).
  void tidy() {
    if (kind == WorkoutKind.cardio) {
      sets = null;
      reps = null;
      weightKg = null;
    } else if (kind == WorkoutKind.strength) {
      distanceKm = null;
    }
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'kind': kind.code,
    'durationMin': durationMin,
    'distanceKm': distanceKm,
    'calories': calories,
    'sets': sets,
    'reps': reps,
    'weightKg': weightKg,
  };
}

class WorkoutReading {
  WorkoutReading(this.items, this.notes, this.rawText);
  final List<WorkoutDraft> items;
  final String notes;
  final String rawText;
}

/// What the user wants from an AI training plan.
class PlanRequest {
  const PlanRequest({
    required this.equipment,
    required this.goal,
    required this.minutes,
    required this.level,
    this.extra = '',
  });

  final String equipment;
  final String goal;
  final int minutes;
  final String level;
  final String extra;
}

/// Workout features built on the provider's general request ([AiProvider.chat]),
/// so both sources work without anything provider-specific.
abstract final class WorkoutAi {
  static const maxPhotos = 4;

  static const photoPrompt = '''
你是運動紀錄助手。照片可能是：運動後器材的結算畫面（跑步機、飛輪、划船機、橢圓機、手錶或 App 的運動總結），或健身器材／動作的照片。
只輸出一個 JSON 物件，不要加任何其他文字或 Markdown：
{"items":[{"kind":"cardio 或 strength 或 other","name":"運動名稱（繁體中文，如 跑步機、坐姿推胸機、啞鈴肩推）","durationMin":分鐘或null,"distanceKm":公里或null,"calories":畫面顯示的消耗大卡或null,"sets":組數或null,"reps":每組次數或null,"weightKg":重量公斤或null}],"notes":"讀取依據、單位換算或看不清楚之處（繁體中文，簡短）"}
規則：
- 結算畫面只讀出「實際顯示」的數字，不可推估；時間 mm:ss 或 h:mm:ss 換算成分鐘（可有小數）；英里換算公里、磅換算公斤，並在 notes 註明。
- 器材或動作照片：只辨認器材與動作名稱、類型；組數、次數、重量除非照片上清楚寫出或使用者有說明，否則填 null，calories 填 null。
- 同一台器材在多張照片出現只列一次。
- 看不出與運動有關時 items 用空陣列並在 notes 說明。''';

  static String photoRequest(String hint, int photos) => [
    photoPrompt,
    if (photos > 1) '共 $photos 張照片。',
    if (hint.trim().isNotEmpty) '使用者補充（組數、次數、重量等以此為準）：${hint.trim()}',
  ].join('\n\n');

  static const planPrompt = '''
你是健身教練。請依使用者的器材、目標、時間與程度，設計「一次」的訓練菜單。
只輸出一個 JSON 物件，不要加任何其他文字或 Markdown：
{"name":"菜單名稱（繁體中文，12 字內）","items":[{"name":"動作名稱","kind":"strength 或 cardio 或 other","sets":組數或null,"reps":每組次數或null,"weightKg":null,"durationMin":分鐘或null,"note":"動作重點或強度提示（簡短）"}],"notes":"整體說明：順序、休息時間、強度調整與安全提醒（繁體中文，簡短）"}
規則：
- 只用使用者擁有的器材（含照片中看得到的器材）與徒手動作；包含暖身與收操伸展。
- 總時間接近使用者給的分鐘數；初學者給保守的組數與強度；weightKg 一律 null，由使用者依自己能力填。
- 不評論使用者的身材、外表或體重；不做醫療診斷，有傷病時在 notes 提醒先諮詢醫師或物理治療師。
- 項目最多 15 個。''';

  static String planRequest(PlanRequest r, {required int photos}) => [
    planPrompt,
    '使用者器材：${r.equipment.trim().isEmpty ? '（未填寫，請以照片中的器材為準；沒有照片就用徒手動作）' : r.equipment.trim()}',
    if (photos > 0) '附 $photos 張器材照片，請先辨認照片中的器材。',
    '目標：${r.goal}',
    '時間：約 ${r.minutes} 分鐘',
    '程度：${r.level}',
    if (r.extra.trim().isNotEmpty) '補充：${r.extra.trim()}',
  ].join('\n');

  static Future<WorkoutReading> readPhotos(
    AiProvider provider, {
    required String model,
    required List<AiImage> images,
    String hint = '',
  }) async {
    if (images.isEmpty) throw AiException('請先拍照或選照片');
    final text = await provider.chat(
      model: model,
      prompt: photoRequest(hint, images.length),
      images: images,
    );
    return parseReading(text);
  }

  static Future<({WorkoutPlan plan, String rawText})> makePlan(
    AiProvider provider, {
    required String model,
    required PlanRequest request,
    List<AiImage> images = const [],
    required WorkoutPlan Function(String name, List<PlanItem> items, String notes) create,
  }) async {
    final text = await provider.chat(
      model: model,
      prompt: planRequest(request, photos: images.length),
      images: images,
    );
    final p = parsePlan(text);
    return (plan: create(p.name, p.items, p.notes), rawText: text);
  }

  // ------------------------------------------------------------- parsing

  static double? _num(Object? v, double max) {
    final d = switch (v) {
      num n => n.toDouble(),
      String s => double.tryParse(s.trim()),
      _ => null,
    };
    if (d == null || !d.isFinite || d <= 0) return null;
    if (d > max) throw AiException('AI 回傳的數值不合理（$d），請重試或手動輸入');
    return d;
  }

  static int? _int(Object? v, int max) => _num(v, max.toDouble())?.round();

  static String _text(Object? v, int max) {
    final s = v is String ? v.trim() : '';
    return s.length > max ? s.substring(0, max) : s;
  }

  /// Model output → drafts. Out-of-range numbers fail instead of being kept.
  static WorkoutReading parseReading(String text) {
    final json = AiParsing.extractJson(text);
    final raw = json['items'];
    final items = <WorkoutDraft>[];
    if (raw is List) {
      for (final i in raw) {
        if (i is! Map) continue;
        final name = _text(i['name'], 80);
        if (name.isEmpty) continue;
        items.add(
          WorkoutDraft(
            name: name,
            kind: WorkoutKind.loose(i['kind']),
            durationMin: _num(i['durationMin'], WorkoutLimits.minutes),
            distanceKm: _num(i['distanceKm'], WorkoutLimits.km),
            calories: _num(i['calories'], WorkoutLimits.kcal),
            sets: _int(i['sets'], WorkoutLimits.sets),
            reps: _int(i['reps'], WorkoutLimits.reps),
            weightKg: _num(i['weightKg'], WorkoutLimits.kg),
          ),
        );
      }
    }
    return WorkoutReading(items, _text(json['notes'], 500), text);
  }

  static ({String name, List<PlanItem> items, String notes}) parsePlan(String text) {
    final json = AiParsing.extractJson(text);
    final raw = json['items'];
    final items = <PlanItem>[];
    if (raw is List) {
      for (final i in raw) {
        if (i is! Map || items.length >= WorkoutPlan.maxItems) continue;
        final name = _text(i['name'], 80);
        if (name.isEmpty) continue;
        items.add(
          PlanItem(
            name: name,
            kind: WorkoutKind.loose(i['kind']),
            sets: _int(i['sets'], WorkoutLimits.sets),
            reps: _int(i['reps'], WorkoutLimits.reps),
            weightKg: _num(i['weightKg'], WorkoutLimits.kg),
            durationMin: _num(i['durationMin'], WorkoutLimits.minutes),
            note: _text(i['note'], 300),
          ),
        );
      }
    }
    if (items.isEmpty) throw AiException('AI 沒有產生任何動作，請補充器材或目標後重試');
    final name = _text(json['name'], 40);
    return (name: name.isEmpty ? 'AI 訓練菜單' : name, items: items, notes: _text(json['notes'], 2000));
  }
}
