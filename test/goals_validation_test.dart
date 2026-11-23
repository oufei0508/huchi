import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/core/models/app_settings.dart';
import 'package:shiji/core/services/goal_linker.dart';
import 'package:shiji/core/services/validation.dart';

void main() {
  group('goal linkage (4 / 9 / 4)', () {
    test('editing a macro recomputes calories and leaves the others', () {
      final g = MacroGoals.fromMacros(protein: 100, fat: 50, carbs: 200);
      expect(g.calories, 1650);
      final p = g.withProtein(120);
      expect(p.calories, 1730);
      expect((p.fat, p.carbs), (50, 200));
      expect(g.withFat(60).calories, 1740);
      expect(g.withCarbs(250).calories, 1850);
    });

    test('editing calories scales all three macros by the same ratio', () {
      final g = MacroGoals.fromMacros(protein: 100, fat: 50, carbs: 200);
      final h = g.withCalories(1980); // ×1.2
      expect(h.calories, 1980);
      expect(h.protein, closeTo(120, 1e-9));
      expect(h.fat, closeTo(60, 1e-9));
      expect(h.carbs, closeTo(240, 1e-9));
      expect(h.macroEnergy, closeTo(1980, 1e-9));
      final before = g.energyShare, after = h.energyShare;
      expect(after.protein, closeTo(before.protein, 1e-12));
      expect(after.fat, closeTo(before.fat, 1e-12));
    });

    test('repeated calorie edits do not drift (full precision kept)', () {
      final start = MacroGoals.fromMacros(protein: 137, fat: 61, carbs: 203);
      var g = start;
      for (var i = 0; i < 500; i++) {
        g = g.withCalories(1234.56).withCalories(3210.98).withCalories(start.calories);
      }
      expect(g.protein, closeTo(137, 1e-7));
      expect(g.fat, closeTo(61, 1e-7));
      expect(g.carbs, closeTo(203, 1e-7));
      // What this guards against: re-reading the rounded 2-decimal text.
      // 100 g → ×(1000/1650) shows "60.61" → back ×1.65 gives 100.01, not 100.
      final base = MacroGoals.fromMacros(protein: 100, fat: 50, carbs: 200);
      final shown = double.parse(base.withCalories(1000).protein.toStringAsFixed(2));
      expect(shown, 60.61);
      expect((shown * 1650 / 1000).toStringAsFixed(2), '100.01');
      final precise = base.withCalories(1000).withCalories(1650);
      expect(precise.protein, closeTo(100, 1e-9));
      expect(precise.protein.toStringAsFixed(2), '100.00');
    });

    test('ratio comes from macro energy even if stored calories disagree', () {
      // Legacy-style goal: calories do not equal 4/9/4 of the grams (1650).
      const legacy = MacroGoals(calories: 2000, protein: 100, fat: 50, carbs: 200);
      final g = legacy.withCalories(3300);
      expect(g.protein, closeTo(200, 1e-9));
      expect(g.macroEnergy, closeTo(3300, 1e-9));
    });

    test('all-zero macros fall back to a default split', () {
      const zero = MacroGoals(calories: 0, protein: 0, fat: 0, carbs: 0);
      final g = zero.withCalories(2000);
      expect(g.macroEnergy, closeTo(2000, 1e-9));
      expect(g.protein, greaterThan(0));
      expect(zero.energyShare.protein, 0);
    });

    test('settings map keeps full precision; display uses two decimals', () {
      final goals = MacroGoals.fromMacros(
        protein: 100,
        fat: 50,
        carbs: 200,
      ).withCalories(2000);
      final s = AppSettings.defaults('Asia/Taipei').copyWith(goals: goals);
      final back = AppSettings.fromMap(s.toMap(), AppSettings.defaults('UTC'));
      expect(back.goals.protein, goals.protein, reason: 'bit-for-bit');
      expect(back.goals.fat, goals.fat);
      expect(fmt2(goals.protein), '121.21');
      expect(fmt2(goals.fat), '60.61');
      expect(fmt2(2000.0), '2000');
    });

    test('invalid stored settings are rejected', () {
      final d = AppSettings.defaults('UTC');
      expect(
        () => AppSettings.fromMap({AppSettings.kCutoff: '1500'}, d),
        throwsFormatException,
      );
      expect(
        () => AppSettings.fromMap({AppSettings.kGoalProtein: 'abc'}, d),
        throwsFormatException,
      );
      expect(
        () => AppSettings.fromMap({AppSettings.kTheme: 'neon'}, d),
        throwsFormatException,
      );
      expect(
        () => AppSettings.fromMap({AppSettings.kAiProvider: 'other'}, d),
        throwsFormatException,
      );
      expect(
        () => AppSettings.fromMap({AppSettings.kClaudeModel: 'sonnet --bare'}, d),
        throwsFormatException,
      );
    });

    test('analysis source: both choices round-trip, old data defaults to GPT', () {
      final d = AppSettings.defaults('UTC');
      expect(d.aiProvider, AiProviderKind.chatgpt);
      // Settings written by 1.0.0 have neither key.
      final old = Map.of(d.toMap())
        ..remove(AppSettings.kAiProvider)
        ..remove(AppSettings.kClaudeModel);
      final fromOld = AppSettings.fromMap(old, d);
      expect((fromOld.aiProvider, fromOld.claudeModel), (AiProviderKind.chatgpt, ''));
      // Switching keeps each source's own model choice.
      final s = d.copyWith(aiModel: 'gpt-x', aiModelLabel: 'GPT X', claudeModel: 'sonnet');
      final claude = AppSettings.fromMap(s.copyWith(aiProvider: AiProviderKind.claude).toMap(), d);
      expect(claude.aiProvider, AiProviderKind.claude);
      expect((claude.aiModel, claude.aiModelLabel, claude.claudeModel), ('gpt-x', 'GPT X', 'sonnet'));
      expect(AiProviderKind.labelFor('claude-subscription'), 'Claude 訂閱');
      expect(AiProviderKind.labelFor('chatgpt-subscription'), 'GPT 訂閱');
      expect(AiProviderKind.labelFor('something-else'), 'something-else');
    });
  });

  group('validation', () {
    test('number parsing accepts full-width digits and separators', () {
      expect(Validation.parseNumber('１２３．５'), 123.5);
      expect(Validation.parseNumber('1,234.5'), 1234.5);
      expect(Validation.parseNumber(' 70.5 '), 70.5);
      expect(Validation.parseNumber('.5'), 0.5);
      expect(Validation.parseNumber('abc'), isNull);
      expect(Validation.parseNumber('1e5'), isNull);
      expect(Validation.parseNumber(''), isNull);
      expect(Validation.parseNumber('1.2.3'), isNull);
    });

    test('field rules', () {
      expect(Validation.weight('70.5'), isNull);
      expect(Validation.weight(''), isNotNull);
      expect(Validation.weight('', required: false), isNull);
      expect(Validation.weight('5'), isNotNull);
      expect(Validation.weight('999'), isNotNull);
      expect(Validation.bodyFat('1'), isNotNull);
      expect(Validation.bodyFat('22.5'), isNull);
      expect(Validation.amount('0'), isNotNull);
      expect(Validation.amount('0.5'), isNull);
      expect(Validation.calories('-1'), isNotNull);
      expect(Validation.calories('0'), isNull);
      expect(Validation.macro('', '纖維', required: false), isNull);
      expect(Validation.macro('3000', '蛋白質'), isNotNull);
      expect(Validation.name('  '), isNotNull);
      expect(Validation.name('雞胸肉'), isNull);
      expect(Validation.height('175'), isNull);
      expect(Validation.height('20'), isNotNull);
      expect(Validation.bodyPair('', ' '), isNotNull);
      expect(Validation.bodyPair('', '20'), isNull);
      expect(Validation.cutoff(1440), isNotNull);
      expect(Validation.cutoff(240), isNull);
    });

    test('formatting trims zeros and handles null', () {
      expect(fmt(70.0), '70');
      expect(fmt(70.25, digits: 2), '70.25');
      expect(fmt(70.25), '70.3');
      expect(fmt(null), '—');
      expect(fmt(-0.001), '0');
      expect(signed(-1.1, digits: 2), '−1.1');
      expect(signed(0.5), '+0.5');
    });
  });
}
