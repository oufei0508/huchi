import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/core/models/app_settings.dart';
import 'package:shiji/core/models/body_profile.dart';
import 'package:shiji/core/services/day_boundary.dart';
import 'package:shiji/core/services/energy.dart';

void main() {
  final today = LogDay(2026, 11, 24);

  test('BMR (Mifflin–St Jeor) and TDEE', () {
    // 30-year-old man, 175 cm, 70 kg: 10*70 + 6.25*175 - 5*30 + 5 = 1648.75
    final m = EnergyCalc.bmr(sex: Sex.male, age: 30, heightCm: 175, weightKg: 70)!;
    expect(m, closeTo(1648.75, 1e-9));
    // Same numbers, woman: -161 instead of +5
    expect(EnergyCalc.bmr(sex: Sex.female, age: 30, heightCm: 175, weightKg: 70), closeTo(1482.75, 1e-9));
    expect(EnergyCalc.tdee(m, ActivityLevel.moderate), closeTo(1648.75 * 1.55, 1e-9));
    expect(EnergyCalc.bmr(sex: Sex.unset, age: 30, heightCm: 175, weightKg: 70), isNull);
    expect(EnergyCalc.bmr(sex: Sex.male, age: null, heightCm: 175, weightKg: 70), isNull);
    expect(EnergyCalc.age(1996, today), 30);
    expect(EnergyCalc.age(2030, today), isNull);
  });

  test('goal plan: daily intake, weekly pace and warnings', () {
    // Lose 5 kg in 100 days: 5*7700/100 = 385 kcal/day below TDEE.
    final p = EnergyCalc.plan(
      currentKg: 70,
      targetKg: 65,
      targetDate: today.addDays(100),
      today: today,
      tdee: 2200,
      bmr: 1600,
    )!;
    expect(p.dailyKcal, closeTo(1815, 1e-9));
    expect(p.weeklyKg, closeTo(-0.35, 1e-9));
    expect(p.warning, isNull);

    // 5 kg in 14 days is far too fast.
    final fast = EnergyCalc.plan(
      currentKg: 70,
      targetKg: 65,
      targetDate: today.addDays(14),
      today: today,
      tdee: 2200,
      bmr: 1600,
    )!;
    expect(fast.warning, contains('往後延'));

    // Past or missing date: no plan.
    expect(
      EnergyCalc.plan(currentKg: 70, targetKg: 65, targetDate: today, today: today, tdee: 2200, bmr: 1600),
      isNull,
    );
  });

  test('body profile is stored with the settings and survives a round trip', () {
    final s = AppSettings.defaults('Asia/Taipei').copyWith(
      body: BodyProfile(
        sex: Sex.female,
        birthYear: 1995,
        activity: ActivityLevel.active,
        targetWeightKg: 55.5,
        targetDate: LogDay(2027, 3, 1),
      ),
    );
    final back = AppSettings.fromMap(s.toMap(), AppSettings.defaults('UTC'));
    expect(back.body.sex, Sex.female);
    expect(back.body.birthYear, 1995);
    expect(back.body.activity, ActivityLevel.active);
    expect(back.body.targetWeightKg, 55.5);
    expect(back.body.targetDate, LogDay(2027, 3, 1));

    // Older backups have none of these keys: defaults.
    final old = AppSettings.fromMap({'time_zone': 'UTC'}, AppSettings.defaults('UTC'));
    expect(old.body.sex, Sex.unset);
    expect(old.body.targetWeightKg, isNull);

    // Damaged values are rejected like other settings.
    expect(
      () => AppSettings.fromMap({'body_birth_year': 'abc'}, AppSettings.defaults('UTC')),
      throwsFormatException,
    );
  });
}
