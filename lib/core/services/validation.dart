/// Input parsing, validation and number formatting shared by all forms.
abstract final class Validation {
  /// Accepts ASCII or full-width digits, "," or "，" thousands separators and
  /// a full-width decimal point. Returns null for anything not a finite number.
  static double? parseNumber(String? raw) {
    if (raw == null) return null;
    final b = StringBuffer();
    for (final rune in raw.trim().runes) {
      if (rune >= 0xFF10 && rune <= 0xFF19) {
        b.writeCharCode(rune - 0xFF10 + 0x30);
      } else if (rune == 0xFF0E || rune == 0x3002) {
        b.write('.');
      } else if (rune == 0x2C || rune == 0xFF0C || rune == 0x20) {
        continue;
      } else if (rune == 0xFF0D || rune == 0x2212) {
        b.write('-');
      } else {
        b.writeCharCode(rune);
      }
    }
    final s = b.toString();
    if (s.isEmpty || !RegExp(r'^-?(\d+\.?\d*|\.\d+)$').hasMatch(s)) return null;
    final v = double.tryParse(s);
    return v != null && v.isFinite ? v : null;
  }

  static String? _range(
    String? raw,
    String label,
    double min,
    double max, {
    bool required = true,
    bool exclusiveMin = false,
  }) {
    if (raw == null || raw.trim().isEmpty) {
      return required ? '請輸入$label' : null;
    }
    final v = parseNumber(raw);
    if (v == null) return '$label必須是數字';
    if (exclusiveMin ? v <= min : v < min) {
      return exclusiveMin ? '$label必須大於 ${fmt(min)}' : '$label不可小於 ${fmt(min)}';
    }
    if (v > max) return '$label不可大於 ${fmt(max)}';
    return null;
  }

  static String? name(String? raw, {String label = '名稱', int max = 60}) {
    final v = raw?.trim() ?? '';
    if (v.isEmpty) return '請輸入$label';
    if (v.length > max) return '$label最多 $max 個字';
    return null;
  }

  static String? note(String? raw) =>
      (raw?.length ?? 0) > 300 ? '備註最多 300 個字' : null;

  static String? unit(String? raw) {
    final v = raw?.trim() ?? '';
    if (v.isEmpty) return '請輸入單位';
    if (v.length > 12) return '單位最多 12 個字';
    return null;
  }

  static String? amount(String? raw) =>
      _range(raw, '份量', 0, 100000, exclusiveMin: true);
  static String? calories(String? raw, {bool required = true}) =>
      _range(raw, '熱量', 0, 20000, required: required);
  static String? macro(String? raw, String label, {bool required = true}) =>
      _range(raw, label, 0, 2000, required: required);
  static String? sodium(String? raw) =>
      _range(raw, '鈉', 0, 100000, required: false);
  static String? weight(String? raw, {bool required = true}) =>
      _range(raw, '體重', 20, 400, required: required);
  static String? bodyFat(String? raw, {bool required = true}) =>
      _range(raw, '體脂率', 2, 75, required: required);
  static String? height(String? raw, {bool required = false}) =>
      _range(raw, '身高', 80, 250, required: required);
  static String? goalCalories(String? raw) => _range(raw, '熱量目標', 0, 20000);
  static String? goalMacro(String? raw, String label) =>
      _range(raw, label, 0, 2000);

  /// At least one of weight / body fat must be present.
  static String? bodyPair(String? weight, String? bodyFat) =>
      (weight?.trim().isEmpty ?? true) && (bodyFat?.trim().isEmpty ?? true)
      ? '請至少輸入體重或體脂率'
      : null;

  static String? cutoff(int minutes) =>
      minutes < 0 || minutes > 1439 ? '日結時間必須在 00:00–23:59' : null;
}

/// Formats with up to [digits] decimals and no trailing zeros ("12.5", "70").
String fmt(num? value, {int digits = 1, String dash = '—'}) {
  if (value == null || !value.isFinite) return dash;
  var s = value.toStringAsFixed(digits);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  return s == '-0' ? '0' : s;
}

/// Two-decimal display used for linked goal fields.
String fmt2(num? value) => fmt(value, digits: 2);

String signed(num value, {int digits = 1}) =>
    '${value >= 0 ? '+' : '−'}${fmt(value.abs(), digits: digits)}';
