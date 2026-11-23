import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/features/dashboard/fox_lines.dart';
import 'package:shiji/widgets/fox_mascot.dart';

void main() {
  test('over the calorie goal: always gentle, never teasing', () {
    for (final hour in [8, 13, 19, 22]) {
      final l = foxLine(hour: hour, entriesToday: 5, calories: 2600, calorieGoal: 2000);
      expect(l.mood, FoxMood.gentle);
      expect(l.text, isNot(contains('弱')));
      expect(l.text, isNot(contains('胖')));
    }
  });

  test('teasing is only about logging', () {
    expect(foxLine(hour: 15, entriesToday: 0, calories: 0, calorieGoal: 2000).mood, FoxMood.smug);
    expect(foxLine(hour: 8, entriesToday: 0, calories: 0, calorieGoal: 2000).mood, FoxMood.happy);
    expect(foxLine(hour: 23, entriesToday: 2, calories: 900, calorieGoal: 2000).mood, FoxMood.gentle);
  });

  test('no line mentions weight, body fat or appearance', () {
    for (final hour in [0, 6, 10, 12, 18, 23]) {
      for (final n in [0, 1, 4]) {
        for (final kcal in [0.0, 1500.0, 3000.0]) {
          final t = foxLine(hour: hour, entriesToday: n, calories: kcal, calorieGoal: 2000).text;
          for (final word in ['體重', '體脂', '胖', '瘦', '身材', '肚子']) {
            expect(t, isNot(contains(word)), reason: '$hour/$n/$kcal');
          }
        }
      }
    }
  });
}
