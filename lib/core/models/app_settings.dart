import '../services/goal_linker.dart';
import 'ai_persona.dart';
import 'body_profile.dart';
import 'reminders.dart';

enum AppThemeMode {
  system('system', '跟隨系統'),
  light('light', '淺色'),
  dark('dark', '深色');

  const AppThemeMode(this.code, this.label);
  final String code;
  final String label;
}

/// Which subscription-backed analysis source is selected. Both stay
/// available; choosing one never changes or signs out the other.
enum AiProviderKind {
  chatgpt('chatgpt', 'chatgpt-subscription', 'GPT 訂閱'),
  claude('claude', 'claude-subscription', 'Claude 訂閱');

  const AiProviderKind(this.code, this.providerId, this.label);
  final String code;

  /// Value stored with each analysis record (`ai_analyses.provider`).
  final String providerId;
  final String label;

  /// Label for a stored provider id; unknown ids are shown as they are.
  static String labelFor(String providerId) {
    for (final k in values) {
      if (k.providerId == providerId) return k.label;
    }
    return providerId;
  }
}

/// Typed view of the key/value `settings` table. Nothing secret lives here.
class AppSettings {
  const AppSettings({
    required this.timeZone,
    required this.dayCutoffMinutes,
    required this.goals,
    this.themeMode = AppThemeMode.system,
    this.aiModel = '',
    this.aiModelLabel = '',
    this.aiProvider = AiProviderKind.chatgpt,
    this.claudeModel = '',
    this.body = const BodyProfile(),
    this.persona = AiPersona.defaults,
    this.reminders = const Reminders(),
    this.gymEquipment = '',
    this.checkUpdates = true,
    this.skippedUpdate = '',
  });

  factory AppSettings.defaults(String timeZone) => AppSettings(
    timeZone: timeZone,
    dayCutoffMinutes: 0,
    goals: MacroGoals.standard,
  );

  /// Parses stored key/values; missing keys fall back to [fallback], invalid
  /// values throw [FormatException] (used to reject damaged backups).
  factory AppSettings.fromMap(Map<String, String> map, AppSettings fallback) {
    double num_(String key, double dflt, double max) {
      final raw = map[key];
      if (raw == null) return dflt;
      final v = double.tryParse(raw);
      if (v == null || !v.isFinite || v < 0 || v > max) {
        throw FormatException('settings.$key 數值無效');
      }
      return v;
    }

    final cutoff = num_(kCutoff, fallback.dayCutoffMinutes.toDouble(), 1439);
    if (cutoff != cutoff.roundToDouble()) {
      throw const FormatException('settings.$kCutoff 必須是整數分鐘');
    }
    final theme = map[kTheme];
    return AppSettings(
      timeZone: map[kTimeZone] ?? fallback.timeZone,
      dayCutoffMinutes: cutoff.toInt(),
      goals: MacroGoals(
        calories: num_(kGoalCalories, fallback.goals.calories, 20000),
        protein: num_(kGoalProtein, fallback.goals.protein, 5000),
        fat: num_(kGoalFat, fallback.goals.fat, 2500),
        carbs: num_(kGoalCarbs, fallback.goals.carbs, 5000),
      ),
      themeMode: theme == null
          ? fallback.themeMode
          : AppThemeMode.values.firstWhere(
              (t) => t.code == theme,
              orElse: () => throw const FormatException('settings.theme 無效'),
            ),
      aiModel: map[kAiModel] ?? fallback.aiModel,
      aiModelLabel: map[kAiModelLabel] ?? fallback.aiModelLabel,
      aiProvider: map[kAiProvider] == null
          ? fallback.aiProvider
          : AiProviderKind.values.firstWhere(
              (k) => k.code == map[kAiProvider],
              orElse: () =>
                  throw const FormatException('settings.ai_provider 無效'),
            ),
      claudeModel: _claudeModel(map[kClaudeModel]) ?? fallback.claudeModel,
      body: BodyProfile.fromMap(map, fallback.body),
      persona: AiPersona.fromMap(map, fallback.persona),
      reminders: Reminders.fromMap(map, fallback.reminders),
      gymEquipment: _equipment(map[kGymEquipment]) ?? fallback.gymEquipment,
      checkUpdates: switch (map[kCheckUpdates]) {
        null => fallback.checkUpdates,
        '1' => true,
        '0' => false,
        _ => throw const FormatException('settings.check_updates 無效'),
      },
      skippedUpdate: _version(map[kSkippedUpdate]) ?? fallback.skippedUpdate,
    );
  }

  static String? _equipment(String? raw) {
    if (raw != null && raw.length > maxEquipment) {
      throw const FormatException('settings.gym_equipment 太長');
    }
    return raw;
  }

  static String? _version(String? raw) {
    if (raw != null && raw.length > 20) {
      throw const FormatException('settings.skipped_update 無效');
    }
    return raw;
  }

  static const kCheckUpdates = 'check_updates';
  static const kSkippedUpdate = 'skipped_update';
  static const maxEquipment = 500;
  static const kGymEquipment = 'gym_equipment';

  static String? _claudeModel(String? raw) {
    if (raw == null) return null;
    if (raw.isNotEmpty && !RegExp(r'^[A-Za-z0-9._\[\]-]{1,80}$').hasMatch(raw)) {
      throw const FormatException('settings.claude_model 無效');
    }
    return raw;
  }

  static const kTimeZone = 'time_zone';
  static const kCutoff = 'day_cutoff_minutes';
  static const kGoalCalories = 'goal_calories';
  static const kGoalProtein = 'goal_protein';
  static const kGoalFat = 'goal_fat';
  static const kGoalCarbs = 'goal_carbs';
  static const kTheme = 'theme';
  static const kAiModel = 'ai_model';
  static const kAiModelLabel = 'ai_model_label';
  static const kAiProvider = 'ai_provider';
  static const kClaudeModel = 'claude_model';

  /// IANA zone id, e.g. Asia/Taipei.
  final String timeZone;

  /// Minutes after local midnight at which a new log day starts (0–1439).
  final int dayCutoffMinutes;
  final MacroGoals goals;
  final AppThemeMode themeMode;

  /// GPT: model slug chosen from the signed-in account's own model list.
  final String aiModel;
  final String aiModelLabel;

  /// Selected analysis source.
  final AiProviderKind aiProvider;

  /// Claude: model alias passed to Claude Code; empty = Claude Code's default.
  final String claudeModel;

  /// Sex, birth year, activity and weight goal (「我的」 page).
  final BodyProfile body;

  /// The assistant's name, personality, avatar and the user's diet (「AI 人設」).
  final AiPersona persona;

  /// Daily reminder times (phones).
  final Reminders reminders;

  /// Equipment the user has, remembered for AI training plans.
  final String gymEquipment;

  /// Look once per start whether a newer version is published.
  final bool checkUpdates;

  /// A newer version the user chose not to be told about again.
  final String skippedUpdate;

  AppSettings copyWith({
    String? timeZone,
    int? dayCutoffMinutes,
    MacroGoals? goals,
    AppThemeMode? themeMode,
    String? aiModel,
    String? aiModelLabel,
    AiProviderKind? aiProvider,
    String? claudeModel,
    BodyProfile? body,
    AiPersona? persona,
    Reminders? reminders,
    String? gymEquipment,
    bool? checkUpdates,
    String? skippedUpdate,
  }) => AppSettings(
    timeZone: timeZone ?? this.timeZone,
    dayCutoffMinutes: dayCutoffMinutes ?? this.dayCutoffMinutes,
    goals: goals ?? this.goals,
    themeMode: themeMode ?? this.themeMode,
    aiModel: aiModel ?? this.aiModel,
    aiModelLabel: aiModelLabel ?? this.aiModelLabel,
    aiProvider: aiProvider ?? this.aiProvider,
    claudeModel: claudeModel ?? this.claudeModel,
    body: body ?? this.body,
    persona: persona ?? this.persona,
    reminders: reminders ?? this.reminders,
    gymEquipment: gymEquipment ?? this.gymEquipment,
    checkUpdates: checkUpdates ?? this.checkUpdates,
    skippedUpdate: skippedUpdate ?? this.skippedUpdate,
  );

  /// Doubles are written with their shortest round-trip representation, so
  /// the stored goal keeps full precision.
  Map<String, String> toMap() => {
    kTimeZone: timeZone,
    kCutoff: '$dayCutoffMinutes',
    kGoalCalories: '${goals.calories}',
    kGoalProtein: '${goals.protein}',
    kGoalFat: '${goals.fat}',
    kGoalCarbs: '${goals.carbs}',
    kTheme: themeMode.code,
    kAiModel: aiModel,
    kAiModelLabel: aiModelLabel,
    kAiProvider: aiProvider.code,
    kClaudeModel: claudeModel,
    ...body.toMap(),
    ...persona.toMap(),
    ...reminders.toMap(),
    kGymEquipment: gymEquipment,
    kCheckUpdates: checkUpdates ? '1' : '0',
    kSkippedUpdate: skippedUpdate,
  };
}
