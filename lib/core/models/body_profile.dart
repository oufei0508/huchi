import '../services/day_boundary.dart';

enum Sex {
  unset('', '未設定'),
  male('male', '男'),
  female('female', '女');

  const Sex(this.code, this.label);
  final String code;
  final String label;
}

/// Activity factors for estimating daily energy use from BMR.
enum ActivityLevel {
  sedentary('sedentary', '久坐', '幾乎不運動', 1.2),
  light('light', '輕度', '每週運動 1–3 天', 1.375),
  moderate('moderate', '中度', '每週運動 3–5 天', 1.55),
  active('active', '高度', '每週運動 6–7 天', 1.725),
  veryActive('very_active', '非常高', '體力工作或一天練兩次', 1.9);

  const ActivityLevel(this.code, this.label, this.hint, this.factor);
  final String code;
  final String label;
  final String hint;
  final double factor;
}

/// Personal details used for energy estimates and the weight goal. Stored
/// with the other settings (so it is in backups); every field is optional.
class BodyProfile {
  const BodyProfile({
    this.sex = Sex.unset,
    this.birthYear,
    this.activity = ActivityLevel.light,
    this.targetWeightKg,
    this.targetDate,
  });

  final Sex sex;
  final int? birthYear;
  final ActivityLevel activity;
  final double? targetWeightKg;
  final LogDay? targetDate;

  static const kSex = 'body_sex';
  static const kBirthYear = 'body_birth_year';
  static const kActivity = 'body_activity';
  static const kTargetWeight = 'target_weight_kg';
  static const kTargetDate = 'target_date';

  BodyProfile copyWith({
    Sex? sex,
    int? Function()? birthYear,
    ActivityLevel? activity,
    double? Function()? targetWeightKg,
    LogDay? Function()? targetDate,
  }) => BodyProfile(
    sex: sex ?? this.sex,
    birthYear: birthYear == null ? this.birthYear : birthYear(),
    activity: activity ?? this.activity,
    targetWeightKg: targetWeightKg == null ? this.targetWeightKg : targetWeightKg(),
    targetDate: targetDate == null ? this.targetDate : targetDate(),
  );

  Map<String, String> toMap() => {
    kSex: sex.code,
    kBirthYear: birthYear?.toString() ?? '',
    kActivity: activity.code,
    kTargetWeight: targetWeightKg?.toString() ?? '',
    kTargetDate: targetDate?.key ?? '',
  };

  /// Missing keys keep [fallback]; an empty value means "not set"; anything
  /// else that does not parse throws [FormatException] (damaged backup).
  factory BodyProfile.fromMap(Map<String, String> m, BodyProfile fallback) {
    T pick<T>(String key, T keep, T Function(String) parse) {
      final raw = m[key];
      if (raw == null) return keep;
      return parse(raw);
    }

    Never bad(String key) => throw FormatException('settings.$key 無效');

    return BodyProfile(
      sex: pick(kSex, fallback.sex, (v) => Sex.values.firstWhere((s) => s.code == v, orElse: () => bad(kSex))),
      birthYear: pick(kBirthYear, fallback.birthYear, (v) {
        if (v.isEmpty) return null;
        final y = int.tryParse(v);
        return y != null && y >= 1900 && y <= 2100 ? y : bad(kBirthYear);
      }),
      activity: pick(
        kActivity,
        fallback.activity,
        (v) => ActivityLevel.values.firstWhere((a) => a.code == v, orElse: () => bad(kActivity)),
      ),
      targetWeightKg: pick(kTargetWeight, fallback.targetWeightKg, (v) {
        if (v.isEmpty) return null;
        final w = double.tryParse(v);
        return w != null && w.isFinite && w >= 20 && w <= 400 ? w : bad(kTargetWeight);
      }),
      targetDate: pick(kTargetDate, fallback.targetDate, (v) {
        if (v.isEmpty) return null;
        try {
          return LogDay.parse(v);
        } on FormatException {
          bad(kTargetDate);
        }
      }),
    );
  }
}
