import 'dart:convert';

import 'records.dart';

enum WorkoutKind {
  cardio('cardio', '有氧', 7.0),
  strength('strength', '重訓', 5.0),
  other('other', '其他', 4.0);

  const WorkoutKind(this.code, this.label, this.met);
  final String code;
  final String label;

  /// Typical MET (moderate effort), used only for the optional estimate.
  final double met;

  static WorkoutKind parse(Object? code) => values.firstWhere(
    (k) => k.code == code,
    orElse: () => throw FormatException('未知的運動類型：$code'),
  );

  /// Lenient form for model output: anything unknown is "other".
  static WorkoutKind loose(Object? code) =>
      values.firstWhere((k) => k.code == code, orElse: () => other);
}

/// Value limits shared by records, drafts and plan items.
abstract final class WorkoutLimits {
  static const minutes = 1440.0;
  static const km = 500.0;
  static const kcal = 10000.0;
  static const sets = 100;
  static const reps = 1000;
  static const kg = 1000.0;
}

/// One finished exercise: a cardio session (time / distance / kcal from the
/// machine) or a strength exercise (sets × reps × weight).
class Workout {
  const Workout({
    required this.id,
    required this.meta,
    required this.doneAt,
    required this.kind,
    required this.name,
    this.durationMin,
    this.distanceKm,
    this.calories,
    this.sets,
    this.reps,
    this.weightKg,
    this.note = '',
    this.source = 'manual',
    this.aiAnalysisId,
  });

  /// 'manual', 'ai_photo' (read from a photo, then confirmed) or 'plan'.
  static const sources = {'manual', 'ai_photo', 'plan'};

  factory Workout.fromRow(Map<String, Object?> row) {
    final r = RowReader(Tables.workouts, row);
    int? whole(String column, int max) {
      final v = r.numberOrNull(column, min: 0, max: max.toDouble());
      if (v == null) return null;
      if (v != v.roundToDouble()) throw FormatException('${Tables.workouts}.$column 必須是整數');
      return v.toInt();
    }

    final source = r.text('source', max: 20);
    if (!sources.contains(source)) throw const FormatException('workouts.source 無效');
    return Workout(
      id: r.id(),
      meta: RecordMeta.read(r),
      doneAt: r.time('done_at'),
      kind: WorkoutKind.parse(row['kind']),
      name: r.text('name', max: 80),
      durationMin: r.numberOrNull('duration_min', max: WorkoutLimits.minutes),
      distanceKm: r.numberOrNull('distance_km', max: WorkoutLimits.km),
      calories: r.numberOrNull('calories', max: WorkoutLimits.kcal),
      sets: whole('sets', WorkoutLimits.sets),
      reps: whole('reps', WorkoutLimits.reps),
      weightKg: r.numberOrNull('weight_kg', max: WorkoutLimits.kg),
      note: r.text('note', max: 500),
      source: source,
      aiAnalysisId: r.idOrNull('ai_analysis_id'),
    );
  }

  final String id;
  final RecordMeta meta;
  final DateTime doneAt;
  final WorkoutKind kind;
  final String name;
  final double? durationMin;
  final double? distanceKm;

  /// Burned kcal: read from the machine, typed by the user or the estimate
  /// the user accepted. Never added to the food goal automatically.
  final double? calories;
  final int? sets;
  final int? reps;
  final double? weightKg;
  final String note;
  final String source;
  final String? aiAnalysisId;

  /// "4 組 × 12 下 · 30 kg · 25 分鐘 · 3.2 km"
  String get detail => WorkoutText.detail(
    sets: sets,
    reps: reps,
    weightKg: weightKg,
    durationMin: durationMin,
    distanceKm: distanceKm,
  );

  Workout copyWith({
    DateTime? doneAt,
    WorkoutKind? kind,
    String? name,
    double? Function()? durationMin,
    double? Function()? distanceKm,
    double? Function()? calories,
    int? Function()? sets,
    int? Function()? reps,
    double? Function()? weightKg,
    String? note,
    RecordMeta? meta,
  }) => Workout(
    id: id,
    meta: meta ?? this.meta,
    doneAt: doneAt ?? this.doneAt,
    kind: kind ?? this.kind,
    name: name ?? this.name,
    durationMin: durationMin == null ? this.durationMin : durationMin(),
    distanceKm: distanceKm == null ? this.distanceKm : distanceKm(),
    calories: calories == null ? this.calories : calories(),
    sets: sets == null ? this.sets : sets(),
    reps: reps == null ? this.reps : reps(),
    weightKg: weightKg == null ? this.weightKg : weightKg(),
    note: note ?? this.note,
    source: source,
    aiAnalysisId: aiAnalysisId,
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'done_at': doneAt.toUtc().millisecondsSinceEpoch,
    'kind': kind.code,
    'name': name,
    'duration_min': durationMin,
    'distance_km': distanceKm,
    'calories': calories,
    'sets': sets,
    'reps': reps,
    'weight_kg': weightKg,
    'note': note,
    'source': source,
    'ai_analysis_id': aiAnalysisId,
    ...meta.toRow(),
  };
}

abstract final class WorkoutText {
  static String _n(num v) {
    var s = v.toStringAsFixed(1);
    if (s.endsWith('.0')) s = s.substring(0, s.length - 2);
    return s;
  }

  static String detail({
    int? sets,
    int? reps,
    double? weightKg,
    double? durationMin,
    double? distanceKm,
  }) => [
    if (sets != null && reps != null)
      '$sets 組 × $reps 下'
    else if (sets != null)
      '$sets 組'
    else if (reps != null)
      '$reps 下',
    if (weightKg != null && weightKg > 0) '${_n(weightKg)} kg',
    if (durationMin != null) '${_n(durationMin)} 分鐘',
    if (distanceKm != null) '${_n(distanceKm)} km',
  ].join(' · ');
}

/// Optional kcal estimate (MET × body weight × hours). Shown as an estimate
/// the user can accept or change; machines' own numbers are preferred.
abstract final class WorkoutCalc {
  /// Minutes assumed for one strength set including rest.
  static const minutesPerSet = 2.5;

  static double? minutes(WorkoutKind kind, double? durationMin, int? sets) {
    if (durationMin != null && durationMin > 0) return durationMin;
    if (kind == WorkoutKind.strength && sets != null && sets > 0) return sets * minutesPerSet;
    return null;
  }

  static double? estimateKcal({
    required WorkoutKind kind,
    double? durationMin,
    int? sets,
    double? bodyWeightKg,
  }) {
    final m = minutes(kind, durationMin, sets);
    if (m == null || bodyWeightKg == null || bodyWeightKg <= 0) return null;
    return (kind.met * bodyWeightKg * m / 60).roundToDouble();
  }
}

/// One exercise of a training plan.
class PlanItem {
  const PlanItem({
    required this.name,
    this.kind = WorkoutKind.strength,
    this.sets,
    this.reps,
    this.weightKg,
    this.durationMin,
    this.note = '',
  });

  /// Strict: used for stored plans (damaged data is rejected).
  factory PlanItem.fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('菜單項目格式錯誤');
    final name = raw['name'];
    if (name is! String || name.trim().isEmpty || name.length > 80) {
      throw const FormatException('菜單項目名稱無效');
    }
    final note = raw['note'] ?? '';
    if (note is! String || note.length > 300) throw const FormatException('菜單項目備註無效');
    return PlanItem(
      name: name.trim(),
      kind: WorkoutKind.parse(raw['kind']),
      sets: _int(raw['sets'], WorkoutLimits.sets),
      reps: _int(raw['reps'], WorkoutLimits.reps),
      weightKg: _num(raw['weightKg'], WorkoutLimits.kg),
      durationMin: _num(raw['durationMin'], WorkoutLimits.minutes),
      note: note,
    );
  }

  static double? _num(Object? v, double max) {
    if (v == null) return null;
    if (v is! num || !v.isFinite || v < 0 || v > max) throw const FormatException('菜單數值無效');
    return v.toDouble();
  }

  static int? _int(Object? v, int max) {
    final d = _num(v, max.toDouble());
    if (d == null) return null;
    if (d != d.roundToDouble()) throw const FormatException('菜單組數／次數必須是整數');
    return d.toInt();
  }

  final String name;
  final WorkoutKind kind;
  final int? sets;
  final int? reps;
  final double? weightKg;
  final double? durationMin;
  final String note;

  String get detail => WorkoutText.detail(
    sets: sets,
    reps: reps,
    weightKg: weightKg,
    durationMin: durationMin,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'kind': kind.code,
    'sets': sets,
    'reps': reps,
    'weightKg': weightKg,
    'durationMin': durationMin,
    if (note.isNotEmpty) 'note': note,
  };
}

/// A saved training menu: the user's own, or one the AI made and the user
/// saved (possibly after editing).
class WorkoutPlan {
  const WorkoutPlan({
    required this.id,
    required this.meta,
    required this.name,
    required this.items,
    this.notes = '',
    this.source = 'manual',
  });

  static const maxItems = 40;

  factory WorkoutPlan.fromRow(Map<String, Object?> row) {
    final r = RowReader(Tables.workoutPlans, row);
    final source = r.text('source', max: 20);
    if (source != 'manual' && source != 'ai') {
      throw const FormatException('workout_plans.source 無效');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(r.text('items_json', max: 40000));
    } on FormatException {
      throw const FormatException('workout_plans.items_json 不是有效的 JSON');
    }
    if (decoded is! List || decoded.length > maxItems) {
      throw const FormatException('workout_plans.items_json 必須是項目清單');
    }
    return WorkoutPlan(
      id: r.id(),
      meta: RecordMeta.read(r),
      name: r.text('name', max: 80),
      items: [for (final i in decoded) PlanItem.fromJson(i)],
      notes: r.text('notes', max: 2000),
      source: source,
    );
  }

  final String id;
  final RecordMeta meta;
  final String name;
  final List<PlanItem> items;
  final String notes;
  final String source;

  WorkoutPlan copyWith({String? name, List<PlanItem>? items, String? notes, RecordMeta? meta}) =>
      WorkoutPlan(
        id: id,
        meta: meta ?? this.meta,
        name: name ?? this.name,
        items: items ?? this.items,
        notes: notes ?? this.notes,
        source: source,
      );

  Map<String, Object?> toRow() => {
    'id': id,
    'name': name,
    'items_json': jsonEncode([for (final i in items) i.toJson()]),
    'notes': notes,
    'source': source,
    ...meta.toRow(),
  };
}
