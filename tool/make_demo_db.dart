// Builds build/demo/shiji.db with two weeks of believable sample data, used
// for README screenshots.
//
//   flutter test tool/make_demo_db.dart
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/app/app_state.dart';
import 'package:shiji/core/models/body_profile.dart';
import 'package:shiji/core/models/meal_combo.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/repositories/sqlite_store.dart';

import '../test/support/helpers.dart';

void main() {
  test('demo database', () async {
    // Absolute: sqflite resolves relative paths against its own folder.
    final file = File('build/demo/shiji.db').absolute;
    if (file.existsSync()) file.deleteSync();
    file.parent.createSync(recursive: true);
    var now = DateTime.now().toUtc();
    final state = AppState(
      store: SqliteStore(await openFileDatabase(file.path)),
      recovery: MemoryRecoveryStore(),
      deviceTimeZone: 'Asia/Taipei',
      now: () => now,
    );
    await state.load();
    await state.saveProfile(name: '', heightCm: 172);
    await state.saveSettings(state.settings.copyWith(
      body: BodyProfile(
        sex: Sex.male,
        birthYear: 1996,
        activity: ActivityLevel.light,
        targetWeightKg: 68,
        targetDate: state.today.addDays(90),
      ),
    ));

    const meals = <(MealType, String, double, String, double, double, double, double)>[
      (MealType.breakfast, '無糖豆漿', 400, 'ml', 132, 13.6, 7.2, 4.4),
      (MealType.breakfast, '鮪魚蛋餅', 1, '份', 330, 15, 14, 33),
      (MealType.lunch, '雞腿便當', 1, '份', 820, 35, 30, 98),
      (MealType.lunch, '燙青菜', 1, '份', 60, 2, 3, 6),
      (MealType.dinner, '鹹水雞（雞腿、花椰菜、玉米筍）', 1, '份', 360, 32, 14, 22),
      (MealType.dinner, '滷味（豆干、海帶、米血）', 1, '份', 310, 16, 9, 38),
      (MealType.snack, '香蕉', 1, '根', 105, 1.3, 0.4, 27),
      (MealType.snack, '希臘優格', 150, 'g', 145, 15, 6, 8),
    ];
    final rnd = Random(7);
    final base = now;
    for (var d = 13; d >= 0; d--) {
      now = base.subtract(Duration(days: d));
      final day = state.today;
      for (final (i, m) in meals.indexed) {
        if (d == 0 && i >= 4) break; // today: breakfast and lunch so far
        if (rnd.nextInt(5) == 0 && i >= 6) continue;
        await state.addEntry(state.newEntry(
          day: day,
          meal: m.$1,
          name: m.$2,
          amount: m.$3,
          unit: m.$4,
          nutrition: Nutrition(calories: m.$5, protein: m.$6, fat: m.$7, carbs: m.$8),
          eatenAt: state.clock.instantAt(day, 8 + i * 2, 10),
        ));
      }
      await state.addMetric(
        measuredAt: state.clock.instantAt(day, 7, 30),
        weightKg: 72.4 - (13 - d) * 0.12 + (rnd.nextDouble() - 0.5) * 0.4,
        bodyFatPct: d % 3 == 0 ? 22.5 - (13 - d) * 0.05 : null,
      );
    }
    now = base;
    await state.saveCombo('早餐店老樣子', [
      for (final e in state.entriesOn(state.today)) if (e.meal == MealType.breakfast) ComboItem.fromEntry(e),
    ]);
    await state.saveChatExchange(
      day: state.today.key,
      question: '鹹水雞想點雞腿、花椰菜、玉米筍，大概多少熱量？',
      photoCount: 0,
      answer: '本神使幫你算好了～\n・去皮雞腿一支：約 200 kcal、蛋白質 26 g\n・花椰菜一份：約 30 kcal\n'
          '・玉米筍一份：約 25 kcal\n合計約 255 kcal、蛋白質約 29 g。醬料少放一點會更剛好喔。',
      provider: 'chatgpt-subscription',
    );
    await state.store.close();
    expect(file.existsSync(), isTrue);
  });
}
