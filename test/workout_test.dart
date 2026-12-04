import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/core/models/app_settings.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/models/workout.dart';
import 'package:shiji/core/services/backup_service.dart';
import 'package:shiji/features/ai/ai_provider.dart';
import 'package:shiji/features/workout/workout_ai.dart';

import 'support/helpers.dart';

void main() {
  final now = DateTime.utc(2026, 12, 5, 4); // 12:00 Asia/Taipei

  test('workouts are saved, filed under their day and counted', () async {
    final s = await openState(now: () => now);
    final today = s.today;
    await s.addWorkouts([
      s.newWorkout(day: today, kind: WorkoutKind.cardio, name: '跑步機', durationMin: 30.5, distanceKm: 4.2, calories: 320),
      s.newWorkout(day: today, kind: WorkoutKind.strength, name: '深蹲', sets: 4, reps: 12, weightKg: 40),
      s.newWorkout(day: today.addDays(-1), kind: WorkoutKind.other, name: '瑜珈', durationMin: 40, calories: 120),
    ]);
    expect(s.workoutsOn(today).map((w) => w.name), ['跑步機', '深蹲']);
    expect(s.burnedOn(today), 320);
    expect(s.workoutsOn(today)[1].detail, '4 組 × 12 下 · 40 kg');

    final squat = s.workoutsOn(today)[1];
    await s.updateWorkout(squat.copyWith(sets: () => 5));
    expect(s.workoutsOn(today)[1].sets, 5);
    await s.deleteWorkout(squat.id);
    expect(s.workoutsOn(today).map((w) => w.name), ['跑步機']);
    expect(s.recentWorkoutNames().map((w) => w.name), containsAll(['跑步機', '瑜珈']));
  });

  test('damaged workout and plan rows are rejected', () async {
    final s = await openState(now: () => now);
    final w = s.newWorkout(day: s.today, kind: WorkoutKind.strength, name: '划船', sets: 3);
    expect(Workout.fromRow(w.toRow()).sets, 3);
    expect(() => Workout.fromRow({...w.toRow(), 'sets': 2.5}), throwsFormatException);
    expect(() => Workout.fromRow({...w.toRow(), 'kind': 'flying'}), throwsFormatException);
    expect(() => Workout.fromRow({...w.toRow(), 'source': 'hack'}), throwsFormatException);
    expect(() => Workout.fromRow({...w.toRow(), 'calories': 99999}), throwsFormatException);

    final p = s.newPlan(name: '上半身', items: const [PlanItem(name: '臥推', sets: 4, reps: 10, note: '肩胛收緊')]);
    final back = WorkoutPlan.fromRow(p.toRow());
    expect(back.items.single.note, '肩胛收緊');
    expect(back.items.single.detail, '4 組 × 10 下');
    expect(() => WorkoutPlan.fromRow({...p.toRow(), 'items_json': '{oops'}), throwsFormatException);
    expect(() => WorkoutPlan.fromRow({...p.toRow(), 'items_json': '[{"name":""}]'}), throwsFormatException);
  });

  test('workouts and plans are in the backup; older backups still restore', () async {
    final a = await openState(now: () => now);
    await a.addWorkouts([a.newWorkout(day: a.today, kind: WorkoutKind.cardio, name: '飛輪', calories: 200)]);
    await a.savePlan(a.newPlan(name: '腿日', items: const [PlanItem(name: '腿推')]), isNew: true);
    final bytes = await a.backup.exportBytes();
    final bundle = BackupService.parse(bytes);
    expect(bundle.summary, contains('運動紀錄 1 筆'));
    expect(bundle.summary, contains('訓練菜單 1 筆'));

    final b = await openState(now: () => now);
    await b.restoreBackup(bundle);
    expect(b.workouts.single.name, '飛輪');
    expect(b.plans.single.items.single.name, '腿推');

    final old = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    (old['tables'] as Map)
      ..remove(Tables.workouts)
      ..remove(Tables.workoutPlans);
    old['schemaVersion'] = 3;
    expect(BackupService.parse(utf8.encode(jsonEncode(old))).counts[Tables.workouts], 0);
  });

  test('a treadmill summary is read; impossible numbers are refused', () {
    final r = WorkoutAi.parseReading('''```json
{"items":[{"kind":"cardio","name":"跑步機","durationMin":32.5,"distanceKm":"4.8","calories":356,"sets":null},
{"kind":"weird","name":"不明器材"},{"name":""}],"notes":"時間 32:30 換算"}
```''');
    expect(r.items, hasLength(2));
    final t = r.items.first;
    expect((t.kind, t.durationMin, t.distanceKm, t.calories, t.sets), (WorkoutKind.cardio, 32.5, 4.8, 356.0, null));
    expect(r.items[1].kind, WorkoutKind.other);
    expect(r.notes, contains('32:30'));
    expect(
      () => WorkoutAi.parseReading('{"items":[{"name":"跑步機","calories":99999}]}'),
      throwsA(isA<AiException>()),
    );
  });

  test('an AI plan is parsed; an empty one is an error', () {
    final p = WorkoutAi.parsePlan(
      '{"name":"全身入門","items":[{"name":"跑步機暖身","kind":"cardio","durationMin":5},'
      '{"name":"啞鈴深蹲","kind":"strength","sets":3,"reps":12,"note":"膝蓋對齊腳尖"}],"notes":"組間休息 60 秒"}',
    );
    expect(p.name, '全身入門');
    expect(p.items.map((i) => i.detail), ['5 分鐘', '3 組 × 12 下']);
    expect(p.notes, contains('60 秒'));
    expect(() => WorkoutAi.parsePlan('{"items":[]}'), throwsA(isA<AiException>()));
  });

  test('plan request uses the equipment and keeps the safety rules', () {
    final text = WorkoutAi.planRequest(
      const PlanRequest(equipment: '啞鈴、跑步機', goal: '減脂', minutes: 45, level: '初學', extra: '膝蓋不適'),
      photos: 2,
    );
    expect(text, contains('使用者器材：啞鈴、跑步機'));
    expect(text, contains('附 2 張器材照片'));
    expect(text, contains('約 45 分鐘'));
    expect(text, contains('不評論使用者的身材'));
    expect(WorkoutAi.photoRequest('4 組 12 下', 1), contains('使用者補充'));
  });

  test('kcal estimate needs a body weight and time or sets', () {
    expect(WorkoutCalc.estimateKcal(kind: WorkoutKind.cardio, durationMin: 30, bodyWeightKg: 60), 210);
    expect(WorkoutCalc.estimateKcal(kind: WorkoutKind.strength, sets: 4, bodyWeightKg: 60), 50);
    expect(WorkoutCalc.estimateKcal(kind: WorkoutKind.cardio, durationMin: 30), isNull);
    expect(WorkoutCalc.estimateKcal(kind: WorkoutKind.cardio, bodyWeightKg: 60), isNull);
  });

  test('equipment is remembered in settings; too long is refused', () {
    final s = AppSettings.defaults('Asia/Taipei').copyWith(gymEquipment: '啞鈴、壺鈴');
    expect(AppSettings.fromMap(s.toMap(), AppSettings.defaults('UTC')).gymEquipment, '啞鈴、壺鈴');
    expect(
      () => AppSettings.fromMap({...s.toMap(), AppSettings.kGymEquipment: 'x' * 501}, AppSettings.defaults('UTC')),
      throwsFormatException,
    );
  });

  test('a draft drops values its kind does not show', () {
    final d = WorkoutDraft(name: '跑步', kind: WorkoutKind.cardio, sets: 3, distanceKm: 5)..tidy();
    expect((d.sets, d.distanceKm), (null, 5.0));
    final e = WorkoutDraft(name: '臥推', sets: 3, distanceKm: 5)..tidy();
    expect((e.sets, e.distanceKm), (3, null));
  });
}
