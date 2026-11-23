import 'package:flutter/foundation.dart';

import '../core/models/records.dart';
import '../core/services/day_boundary.dart';

/// UI selections shared between the shell and pages, so the phone's fixed
/// "add" buttons use the same date / meal the food page is showing and the
/// selection survives switching between phone and desktop layouts.
class ViewState extends ChangeNotifier {
  int _tab = 0;
  LogDay? _foodDay;
  MealType? _mealFilter;

  int get tab => _tab;
  set tab(int v) {
    if (v == _tab) return;
    _tab = v;
    notifyListeners();
  }

  /// Null means "follow today".
  LogDay? get foodDay => _foodDay;
  set foodDay(LogDay? v) {
    _foodDay = v;
    notifyListeners();
  }

  MealType? get mealFilter => _mealFilter;
  set mealFilter(MealType? v) {
    _mealFilter = v;
    notifyListeners();
  }
}
