import 'nutrition.dart';
import 'row_reader.dart';

export 'nutrition.dart';
export 'row_reader.dart';

/// Table names, in an order that satisfies references on insert.
abstract final class Tables {
  static const profile = 'profile';
  static const settings = 'settings';
  static const aiAnalyses = 'ai_analyses';
  static const foodPresets = 'food_presets';
  static const bodyMetrics = 'body_metrics';
  static const foodEntries = 'food_entries';
  static const chatMessages = 'chat_messages';
  static const workouts = 'workouts';
  static const workoutPlans = 'workout_plans';
  static const mealCombos = 'meal_combos';

  /// Tables added after schema 1: a backup made before may lack them.
  static const addedLater = {chatMessages, workouts, workoutPlans, mealCombos};

  static const all = [
    profile,
    settings,
    aiAnalyses,
    foodPresets,
    bodyMetrics,
    foodEntries,
    chatMessages,
    workouts,
    workoutPlans,
    mealCombos,
  ];
}

class Profile {
  const Profile({
    required this.id,
    required this.meta,
    this.displayName = '',
    this.heightCm,
  });

  factory Profile.fromRow(Map<String, Object?> row) {
    final r = RowReader(Tables.profile, row);
    return Profile(
      id: r.id(),
      meta: RecordMeta.read(r),
      displayName: r.text('display_name', max: 80),
      heightCm: r.numberOrNull('height_cm', min: 50, max: 280),
    );
  }

  final String id;
  final RecordMeta meta;
  final String displayName;
  final double? heightCm;

  Profile copyWith({String? displayName, double? Function()? heightCm, RecordMeta? meta}) =>
      Profile(
        id: id,
        meta: meta ?? this.meta,
        displayName: displayName ?? this.displayName,
        heightCm: heightCm == null ? this.heightCm : heightCm(),
      );

  Map<String, Object?> toRow() => {
    'id': id,
    'display_name': displayName,
    'height_cm': heightCm,
    ...meta.toRow(),
  };
}

class BodyMetric {
  const BodyMetric({
    required this.id,
    required this.meta,
    required this.measuredAt,
    this.weightKg,
    this.bodyFatPct,
    this.note = '',
    this.source = 'manual',
    this.aiAnalysisId,
  });

  factory BodyMetric.fromRow(Map<String, Object?> row) {
    final r = RowReader(Tables.bodyMetrics, row);
    final m = BodyMetric(
      id: r.id(),
      meta: RecordMeta.read(r),
      measuredAt: r.time('measured_at'),
      weightKg: r.numberOrNull('weight_kg', min: 10, max: 500),
      bodyFatPct: r.numberOrNull('body_fat_pct', min: 1, max: 80),
      note: r.text('note', max: 500),
      source: r.text('source', max: 20),
      aiAnalysisId: r.idOrNull('ai_analysis_id'),
    );
    if (m.weightKg == null && m.bodyFatPct == null) {
      throw const FormatException('body_metrics 必須至少有體重或體脂');
    }
    return m;
  }

  final String id;
  final RecordMeta meta;
  final DateTime measuredAt;
  final double? weightKg;

  /// Always a measured value (scale / report); never estimated from looks.
  final double? bodyFatPct;
  final String note;

  /// 'manual' or 'ai_report' (read from a report, then confirmed by the user).
  final String source;
  final String? aiAnalysisId;

  BodyMetric copyWith({
    DateTime? measuredAt,
    double? Function()? weightKg,
    double? Function()? bodyFatPct,
    String? note,
    RecordMeta? meta,
  }) => BodyMetric(
    id: id,
    meta: meta ?? this.meta,
    measuredAt: measuredAt ?? this.measuredAt,
    weightKg: weightKg == null ? this.weightKg : weightKg(),
    bodyFatPct: bodyFatPct == null ? this.bodyFatPct : bodyFatPct(),
    note: note ?? this.note,
    source: source,
    aiAnalysisId: aiAnalysisId,
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'measured_at': measuredAt.toUtc().millisecondsSinceEpoch,
    'weight_kg': weightKg,
    'body_fat_pct': bodyFatPct,
    'note': note,
    'source': source,
    'ai_analysis_id': aiAnalysisId,
    ...meta.toRow(),
  };
}

class FoodEntry {
  const FoodEntry({
    required this.id,
    required this.meta,
    required this.eatenAt,
    required this.meal,
    required this.name,
    required this.amount,
    required this.unit,
    required this.nutrition,
    this.note = '',
    this.presetId,
    this.aiAnalysisId,
  });

  factory FoodEntry.fromRow(Map<String, Object?> row) {
    final r = RowReader(Tables.foodEntries, row);
    return FoodEntry(
      id: r.id(),
      meta: RecordMeta.read(r),
      eatenAt: r.time('eaten_at'),
      meal: MealType.parse(row['meal']),
      name: r.text('name', max: 120),
      amount: r.number('amount', max: 100000),
      unit: r.text('unit', max: 20),
      nutrition: readNutrition(r),
      note: r.text('note', max: 500),
      presetId: r.idOrNull('preset_id'),
      aiAnalysisId: r.idOrNull('ai_analysis_id'),
    );
  }

  final String id;
  final RecordMeta meta;
  final DateTime eatenAt;
  final MealType meal;
  final String name;

  /// Amount actually eaten; [nutrition] is the total for this amount.
  final double amount;
  final String unit;
  final Nutrition nutrition;
  final String note;
  final String? presetId;
  final String? aiAnalysisId;

  FoodEntry copyWith({
    DateTime? eatenAt,
    MealType? meal,
    String? name,
    double? amount,
    String? unit,
    Nutrition? nutrition,
    String? note,
    RecordMeta? meta,
  }) => FoodEntry(
    id: id,
    meta: meta ?? this.meta,
    eatenAt: eatenAt ?? this.eatenAt,
    meal: meal ?? this.meal,
    name: name ?? this.name,
    amount: amount ?? this.amount,
    unit: unit ?? this.unit,
    nutrition: nutrition ?? this.nutrition,
    note: note ?? this.note,
    presetId: presetId,
    aiAnalysisId: aiAnalysisId,
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'eaten_at': eatenAt.toUtc().millisecondsSinceEpoch,
    'meal': meal.code,
    'name': name,
    'amount': amount,
    'unit': unit,
    ...nutritionRow(nutrition),
    'note': note,
    'preset_id': presetId,
    'ai_analysis_id': aiAnalysisId,
    ...meta.toRow(),
  };
}

class FoodPreset {
  const FoodPreset({
    required this.id,
    required this.meta,
    required this.name,
    required this.servingAmount,
    required this.servingUnit,
    required this.nutrition,
    this.usageCount = 0,
    this.lastUsedAt,
    this.favorite = false,
    this.barcode,
  });

  /// EAN-8 / UPC-A / EAN-13 / GTIN-14 style product codes.
  static final barcodePattern = RegExp(r'^\d{6,14}$');

  factory FoodPreset.fromRow(Map<String, Object?> row) {
    final r = RowReader(Tables.foodPresets, row);
    final barcode = r.textOrNull('barcode', max: 14);
    if (barcode != null && !barcodePattern.hasMatch(barcode)) {
      throw const FormatException('food_presets.barcode 不是有效的條碼');
    }
    return FoodPreset(
      id: r.id(),
      meta: RecordMeta.read(r),
      name: r.text('name', max: 120),
      servingAmount: r.number('serving_amount', min: 1e-6, max: 100000),
      servingUnit: r.text('serving_unit', max: 20),
      nutrition: readNutrition(r),
      usageCount: r.integer('usage_count'),
      lastUsedAt: r.timeOrNull('last_used_at'),
      favorite: r.flag('favorite'),
      barcode: barcode,
    );
  }

  final String id;
  final RecordMeta meta;
  final String name;
  final double servingAmount;
  final String servingUnit;

  /// Nutrition for one [servingAmount] of [servingUnit].
  final Nutrition nutrition;
  final int usageCount;
  final DateTime? lastUsedAt;
  final bool favorite;

  /// Product barcode, so scanning the same package again finds this food.
  final String? barcode;

  FoodPreset copyWith({
    String? name,
    double? servingAmount,
    String? servingUnit,
    Nutrition? nutrition,
    int? usageCount,
    DateTime? lastUsedAt,
    bool? favorite,
    String? barcode,
    RecordMeta? meta,
  }) => FoodPreset(
    id: id,
    meta: meta ?? this.meta,
    name: name ?? this.name,
    servingAmount: servingAmount ?? this.servingAmount,
    servingUnit: servingUnit ?? this.servingUnit,
    nutrition: nutrition ?? this.nutrition,
    usageCount: usageCount ?? this.usageCount,
    lastUsedAt: lastUsedAt ?? this.lastUsedAt,
    favorite: favorite ?? this.favorite,
    barcode: barcode ?? this.barcode,
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'name': name,
    'serving_amount': servingAmount,
    'serving_unit': servingUnit,
    ...nutritionRow(nutrition),
    'usage_count': usageCount,
    'last_used_at': lastUsedAt?.toUtc().millisecondsSinceEpoch,
    'favorite': favorite ? 1 : 0,
    'barcode': barcode,
    ...meta.toRow(),
  };
}

/// One key/value setting row. Typed access lives in AppSettings.
class SettingRow {
  const SettingRow({
    required this.id,
    required this.meta,
    required this.key,
    required this.value,
  });

  factory SettingRow.fromRow(Map<String, Object?> row) {
    final r = RowReader(Tables.settings, row);
    return SettingRow(
      id: r.id(),
      meta: RecordMeta.read(r),
      key: r.text('key', max: 60),
      value: r.text('value', max: 2000),
    );
  }

  final String id;
  final RecordMeta meta;
  final String key;
  final String value;

  Map<String, Object?> toRow() => {
    'id': id,
    'key': key,
    'value': value,
    ...meta.toRow(),
  };
}

enum AiKind {
  foodText('food_text', '文字食物分析'),
  foodPhoto('food_photo', '照片食物分析'),
  bodyReport('body_report', '體脂報告讀取'),
  trendSummary('trend_summary', '趨勢摘要'),
  workoutPhoto('workout_photo', '運動照片讀取'),
  workoutPlan('workout_plan', 'AI 訓練菜單');

  const AiKind(this.code, this.label);
  final String code;
  final String label;

  static AiKind parse(Object? code) => values.firstWhere(
    (k) => k.code == code,
    orElse: () => throw FormatException('未知的 AI 分析類型：$code'),
  );
}

enum AiStatus {
  draft('draft', '待確認'),
  confirmed('confirmed', '已確認'),
  discarded('discarded', '已捨棄');

  const AiStatus(this.code, this.label);
  final String code;
  final String label;

  static AiStatus parse(Object? code) => values.firstWhere(
    (k) => k.code == code,
    orElse: () => throw FormatException('未知的 AI 分析狀態：$code'),
  );
}

/// Audit trail of what the model returned. It is never a food / body record by
/// itself: only user confirmation creates those.
class AiAnalysis {
  const AiAnalysis({
    required this.id,
    required this.meta,
    required this.kind,
    required this.provider,
    required this.model,
    required this.inputText,
    required this.resultJson,
    this.inputImageSha256,
    this.status = AiStatus.draft,
    this.confirmedAt,
  });

  factory AiAnalysis.fromRow(Map<String, Object?> row) {
    final r = RowReader(Tables.aiAnalyses, row);
    return AiAnalysis(
      id: r.id(),
      meta: RecordMeta.read(r),
      kind: AiKind.parse(row['kind']),
      provider: r.text('provider', max: 60),
      model: r.text('model', max: 120),
      inputText: r.text('input_text', max: 20000),
      inputImageSha256: r.textOrNull('input_image_sha256', max: 64),
      resultJson: r.text('result_json', max: 200000),
      status: AiStatus.parse(row['status']),
      confirmedAt: r.timeOrNull('confirmed_at'),
    );
  }

  final String id;
  final RecordMeta meta;
  final AiKind kind;
  final String provider;
  final String model;
  final String inputText;

  /// Only a digest of the picture is kept; the image itself is not stored.
  final String? inputImageSha256;
  final String resultJson;
  final AiStatus status;
  final DateTime? confirmedAt;

  AiAnalysis withStatus(AiStatus status, DateTime now) => AiAnalysis(
    id: id,
    meta: meta.touched(now),
    kind: kind,
    provider: provider,
    model: model,
    inputText: inputText,
    inputImageSha256: inputImageSha256,
    resultJson: resultJson,
    status: status,
    confirmedAt: status == AiStatus.confirmed ? now.toUtc() : confirmedAt,
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'kind': kind.code,
    'provider': provider,
    'model': model,
    'input_text': inputText,
    'input_image_sha256': inputImageSha256,
    'result_json': resultJson,
    'status': status.code,
    'confirmed_at': confirmedAt?.millisecondsSinceEpoch,
    ...meta.toRow(),
  };
}

Nutrition readNutrition(RowReader r) => Nutrition(
  calories: r.number('calories', max: 100000),
  protein: r.number('protein', max: 10000),
  fat: r.number('fat', max: 10000),
  carbs: r.number('carbs', max: 10000),
  fiber: r.numberOrNull('fiber', max: 10000),
  sugar: r.numberOrNull('sugar', max: 10000),
  sodium: r.numberOrNull('sodium', max: 1000000),
);

Map<String, Object?> nutritionRow(Nutrition n) => {
  'calories': n.calories,
  'protein': n.protein,
  'fat': n.fat,
  'carbs': n.carbs,
  'fiber': n.fiber,
  'sugar': n.sugar,
  'sodium': n.sodium,
};


/// One message of the 「問小狐狸」 chat, filed under its log day. Only text
/// is kept (a photo is remembered as a count), so the history stays small.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.meta,
    required this.day,
    required this.fromUser,
    required this.text,
    this.photoCount = 0,
    this.provider = '',
  });

  static final _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  factory ChatMessage.fromRow(Map<String, Object?> row) {
    final r = RowReader(Tables.chatMessages, row);
    final day = r.text('day', max: 10);
    if (!_dayPattern.hasMatch(day)) {
      throw const FormatException('chat_messages.day 不是有效的日期');
    }
    final role = r.text('role', max: 10);
    if (role != 'user' && role != 'assistant') {
      throw const FormatException('chat_messages.role 無效');
    }
    return ChatMessage(
      id: r.id(),
      meta: RecordMeta.read(r),
      day: day,
      fromUser: role == 'user',
      text: r.text('text', max: 20000),
      photoCount: r.integer('photo_count', max: 10),
      provider: r.text('provider', max: 60),
    );
  }

  final String id;
  final RecordMeta meta;

  /// Log-day key, e.g. 2026-11-24.
  final String day;
  final bool fromUser;
  final String text;
  final int photoCount;
  final String provider;

  Map<String, Object?> toRow() => {
    'id': id,
    'day': day,
    'role': fromUser ? 'user' : 'assistant',
    'text': text,
    'photo_count': photoCount,
    'provider': provider,
    ...meta.toRow(),
  };
}
