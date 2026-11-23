import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/records.dart';

/// A packaged food found by its barcode.
class BarcodeProduct {
  const BarcodeProduct({
    required this.code,
    required this.name,
    required this.amount,
    required this.unit,
    required this.nutrition,
  });

  final String code;
  final String name;

  /// Suggested amount: one serving when the package states it, else 100.
  final double amount;

  /// g or ml.
  final String unit;

  /// Nutrition for [amount] [unit].
  final Nutrition nutrition;
}

class BarcodeLookupException implements Exception {
  BarcodeLookupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Looks a barcode up in Open Food Facts, the free, open food database.
/// Only the barcode number is sent. Coverage of Taiwanese products is
/// partial, so "not found" is normal; the app then remembers whatever the
/// user enters for next time.
class BarcodeLookup {
  BarcodeLookup({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;

  static Uri urlFor(String code) => Uri.https(
    'world.openfoodfacts.org',
    '/api/v2/product/$code.json',
    {
      'fields':
          'product_name,product_name_zh,product_name_zh-tw,brands,quantity,'
          'serving_quantity,serving_quantity_unit,nutriments',
    },
  );

  /// Null when the database does not know the code or has no nutrition.
  Future<BarcodeProduct?> find(String code) async {
    if (!FoodPreset.barcodePattern.hasMatch(code)) {
      throw BarcodeLookupException('條碼格式不正確');
    }
    final http.Response res;
    try {
      res = await _http
          .get(urlFor(code), headers: {'User-Agent': 'Huchi/1.13 (personal nutrition diary app)'})
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw BarcodeLookupException('查詢逾時，請檢查網路');
    } on http.ClientException {
      throw BarcodeLookupException('無法連線到食品資料庫，請檢查網路');
    }
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) {
      throw BarcodeLookupException('食品資料庫回應錯誤（HTTP ${res.statusCode}）');
    }
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw BarcodeLookupException('食品資料庫回應格式錯誤');
    }
    return parse(code, j);
  }

  static double? _num(Object? v) {
    final d = v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);
    return d != null && d.isFinite && d >= 0 ? d : null;
  }

  /// Turns an Open Food Facts product response into per-serving nutrition.
  static BarcodeProduct? parse(String code, Object? json) {
    if (json is! Map || json['status'] != 1 || json['product'] is! Map) return null;
    final p = json['product'] as Map;
    final n = p['nutriments'];
    if (n is! Map) return null;

    double? per100(String key) => _num(n['${key}_100g']);
    var kcal = per100('energy-kcal');
    final kj = per100('energy');
    if (kcal == null && kj != null) kcal = kj / 4.184;
    final protein = per100('proteins'), fat = per100('fat'), carbs = per100('carbohydrates');
    if (kcal == null || protein == null || fat == null || carbs == null) return null;

    String? text(String k) {
      final v = p[k];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    final baseName = text('product_name_zh-tw') ?? text('product_name_zh') ?? text('product_name');
    if (baseName == null) return null;
    final brand = text('brands')?.split(',').first.trim();
    final name = brand == null || baseName.contains(brand) ? baseName : '$brand $baseName';

    final quantity = (text('quantity') ?? '').toLowerCase();
    final servingUnit = (text('serving_quantity_unit') ?? '').toLowerCase();
    final liquid = servingUnit == 'ml' || quantity.contains('ml') || quantity.contains('毫升');
    final serving = _num(p['serving_quantity']);
    final amount = serving != null && serving > 0 && serving <= 5000 ? serving : 100.0;
    final f = amount / 100;
    final sodiumG = per100('sodium');
    return BarcodeProduct(
      code: code,
      name: name.length > 120 ? name.substring(0, 120) : name,
      amount: amount,
      unit: liquid ? 'ml' : 'g',
      nutrition: Nutrition(
        calories: kcal * f,
        protein: protein * f,
        fat: fat * f,
        carbs: carbs * f,
        fiber: per100('fiber') == null ? null : per100('fiber')! * f,
        sugar: per100('sugars') == null ? null : per100('sugars')! * f,
        sodium: sodiumG == null ? null : sodiumG * 1000 * f,
      ),
    );
  }
}
