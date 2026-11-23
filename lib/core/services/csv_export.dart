import 'dart:convert';
import 'dart:typed_data';

import '../models/records.dart';
import 'calculations.dart';
import 'day_boundary.dart';

/// Spreadsheet export (analysis only — JSON is the format that can restore).
/// UTF-8 with BOM, CRLF line ends, every field quoted, and text that could be
/// read as a formula neutralised.
abstract final class CsvExport {
  static String _cell(Object? v) {
    if (v == null) return '""';
    var s = v is double ? _num(v) : '$v';
    if (v is String && s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  static String _num(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  static Uint8List _encode(List<List<Object?>> rows) {
    final body = rows.map((r) => r.map(_cell).join(',')).join('\r\n');
    return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('$body\r\n')]);
  }

  static Uint8List foodEntries(Iterable<FoodEntry> entries, DayClock clock) {
    final sorted = entries.toList()
      ..sort((a, b) => a.eatenAt.compareTo(b.eatenAt));
    return _encode([
      [
        '紀錄日', '當地時間', '發生時間UTC', '時區', '餐別', '食物', '份量', '單位',
        '熱量kcal', '蛋白質g', '脂肪g', '碳水g', '纖維g', '糖g', '鈉mg', '備註', 'id',
      ],
      for (final e in sorted)
        [
          clock.dayOf(e.eatenAt).key,
          clock.timeLabel(e.eatenAt),
          e.eatenAt.toUtc().toIso8601String(),
          clock.location.name,
          e.meal.label,
          e.name,
          e.amount,
          e.unit,
          e.nutrition.calories,
          e.nutrition.protein,
          e.nutrition.fat,
          e.nutrition.carbs,
          e.nutrition.fiber,
          e.nutrition.sugar,
          e.nutrition.sodium,
          e.note,
          e.id,
        ],
    ]);
  }

  static Uint8List bodyMetrics(
    Iterable<BodyMetric> metrics,
    DayClock clock,
    double? heightCm,
  ) {
    final sorted = metrics.toList()
      ..sort((a, b) => a.measuredAt.compareTo(b.measuredAt));
    return _encode([
      [
        '紀錄日', '當地時間', '量測時間UTC', '時區', '體重kg', '體脂率%', 'BMI',
        '脂肪量kg', '來源', '備註', 'id',
      ],
      for (final m in sorted)
        [
          clock.dayOf(m.measuredAt).key,
          clock.timeLabel(m.measuredAt),
          m.measuredAt.toUtc().toIso8601String(),
          clock.location.name,
          m.weightKg,
          m.bodyFatPct,
          BodyCalc.bmi(m.weightKg, heightCm),
          BodyCalc.fatMass(m.weightKg, m.bodyFatPct),
          m.source == 'ai_report' ? '報告讀取（已確認）' : '手動',
          m.note,
          m.id,
        ],
    ]);
  }
}
