import 'dart:convert';

import 'records.dart';

/// One food of a [MealCombo]: nutrition is the total for [amount] [unit].
class ComboItem {
  const ComboItem({
    required this.name,
    required this.amount,
    required this.unit,
    required this.nutrition,
  });

  factory ComboItem.fromEntry(FoodEntry e) =>
      ComboItem(name: e.name, amount: e.amount, unit: e.unit, nutrition: e.nutrition);

  /// Strict: used for stored combos (damaged data is rejected).
  factory ComboItem.fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('組合項目格式錯誤');
    final r = RowReader('meal_combos.items_json', Map<String, Object?>.from(raw));
    final name = r.text('name', max: 120).trim();
    if (name.isEmpty) throw const FormatException('組合項目名稱無效');
    return ComboItem(
      name: name,
      amount: r.number('amount', max: 100000),
      unit: r.text('unit', max: 20),
      nutrition: readNutrition(r),
    );
  }

  final String name;
  final double amount;
  final String unit;
  final Nutrition nutrition;

  Map<String, Object?> toJson() => {
    'name': name,
    'amount': amount,
    'unit': unit,
    for (final MapEntry(:key, :value) in nutritionRow(nutrition).entries) key: ?value,
  };
}

/// A meal eaten often (「蛋餅＋豆漿」): saved once, added again as separate
/// food entries with one tap.
class MealCombo {
  const MealCombo({
    required this.id,
    required this.meta,
    required this.name,
    required this.items,
  });

  static const maxItems = 40;
  static const maxName = 40;

  factory MealCombo.fromRow(Map<String, Object?> row) {
    final r = RowReader(Tables.mealCombos, row);
    final Object? decoded;
    try {
      decoded = jsonDecode(r.text('items_json', max: 40000));
    } on FormatException {
      throw const FormatException('meal_combos.items_json 不是有效的 JSON');
    }
    if (decoded is! List || decoded.isEmpty || decoded.length > maxItems) {
      throw const FormatException('meal_combos.items_json 必須是項目清單');
    }
    return MealCombo(
      id: r.id(),
      meta: RecordMeta.read(r),
      name: r.text('name', max: 80),
      items: [for (final i in decoded) ComboItem.fromJson(i)],
    );
  }

  final String id;
  final RecordMeta meta;
  final String name;
  final List<ComboItem> items;

  Nutrition get total => items.fold(Nutrition.zero, (sum, i) => sum + i.nutrition);

  MealCombo copyWith({String? name, List<ComboItem>? items, RecordMeta? meta}) => MealCombo(
    id: id,
    meta: meta ?? this.meta,
    name: name ?? this.name,
    items: items ?? this.items,
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'name': name,
    'items_json': jsonEncode([for (final i in items) i.toJson()]),
    ...meta.toRow(),
  };
}
