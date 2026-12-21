// Timing check with several years of data. Prints how long the operations the
// UI runs take; fails only if something is far too slow (thresholds are loose,
// this runs in a debug VM on a PC, not on a phone).
import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/services/csv_export.dart';

import 'support/helpers.dart';

void main() {
  test('three years of data: load, save, dashboard, trends, search, export', () async {
    final now = DateTime.utc(2026, 10, 6, 4);
    final state = await openState(now: () => now);
    const years = 3, perDay = 6;
    final names = ['白飯', '雞胸肉', '燙青菜', '茶葉蛋', '豆漿', '香蕉', '牛肉麵', '便當', '優格', '沙拉'];

    final entries = <FoodEntry>[];
    for (var d = 0; d < 365 * years; d++) {
      final day = now.subtract(Duration(days: d));
      for (var i = 0; i < perDay; i++) {
        entries.add(food(day.subtract(Duration(hours: i * 2)), names[(d + i) % names.length],
            200 + i * 30, meal: MealType.values[i % 4]));
      }
    }
    await state.store.foodEntries.insertAll(entries);
    for (var d = 0; d < 365 * years; d++) {
      final at = now.subtract(Duration(days: d, hours: 1));
      await state.store.bodyMetrics.upsert(weight(at, 70 + (d % 30) / 10, fat: 20 + (d % 10) / 10));
      if (d.isEven) await state.store.bodyMetrics.upsert(weight(at.add(const Duration(minutes: 30)), 70.4));
    }

    final times = <String, double>{};
    Future<T> time<T>(String label, Future<T> Function() f, {int runs = 5}) async {
      late T r;
      final sw = Stopwatch()..start();
      for (var i = 0; i < runs; i++) {
        r = await f();
      }
      times[label] = sw.elapsedMicroseconds / runs / 1000;
      return r;
    }

    await time('開啟 App 載入全部資料', state.load);
    await time('新增一筆食物（含重新載入）', () => state.addEntry(state.newEntry(
          day: state.today, meal: MealType.snack, name: '測試', amount: 1, unit: '份',
          nutrition: const Nutrition(calories: 100, protein: 1, fat: 1, carbs: 1))));
    await time('首頁今日摘要', () async => state.summaryOn(state.today), runs: 50);
    await time('體重體脂統計（每日平均、7/14/30 天、趨勢）', () async {
      final b = state.body;
      return [b.weightAvg(7), b.weightAvg(30), b.weeklyWeight, b.weightTrend(30), b.fatAvg(14)];
    }, runs: 20);
    await time('近 7 天營養圖表', () async => state.nutritionWindow(), runs: 50);
    await time('首頁每週平均（兩週）', () async => (state.week().average, state.week(weeksAgo: 1).average), runs: 50);
    await time('全部日期搜尋「雞」', () async {
      return state.entries.where((e) => e.name.toLowerCase().contains('雞')).toList()
        ..sort((a, b) => b.eatenAt.compareTo(a.eatenAt));
    }, runs: 20);
    await time('匯出飲食 CSV', () async => CsvExport.foodEntries(state.entries, state.clock), runs: 3);
    await time('產生 JSON 備份', state.backup.exportBytes, runs: 3);

    // ignore: avoid_print
    print('資料量：食物 ${state.entries.length} 筆、身體數據 ${state.metrics.length} 筆');
    for (final e in times.entries) {
      // ignore: avoid_print
      print('${e.value.toStringAsFixed(1).padLeft(8)} ms  ${e.key}');
    }
    expect(state.entries.length, greaterThan(6000));
    for (final e in times.entries) {
      expect(e.value, lessThan(3000), reason: e.key);
    }
  });
}
