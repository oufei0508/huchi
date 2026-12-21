import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/meal_combo.dart';
import '../../core/models/records.dart';
import '../../core/services/barcode_lookup.dart';
import '../../core/services/calculations.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/file_io.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import 'barcode_scan.dart';
import 'meal_combos.dart';

/// Values a new entry can be pre-filled with (copy one entry, AI draft…).
class FoodPrefill {
  const FoodPrefill({
    required this.name,
    required this.amount,
    required this.unit,
    required this.nutrition,
    this.note = '',
    this.presetId,
  });

  factory FoodPrefill.fromEntry(FoodEntry e) => FoodPrefill(
    name: e.name,
    amount: e.amount,
    unit: e.unit,
    nutrition: e.nutrition,
    note: e.note,
    presetId: e.presetId,
  );

  final String name;
  final double amount;
  final String unit;
  final Nutrition nutrition;
  final String note;
  final String? presetId;
}

/// Add / edit one food entry. The same widget is a full-screen page on
/// phones and a dialog on desktop.
class FoodEntryForm extends StatefulWidget {
  const FoodEntryForm({
    super.key,
    required this.day,
    this.meal,
    this.existing,
    this.prefill,
  });

  final LogDay day;
  final MealType? meal;
  final FoodEntry? existing;
  final FoodPrefill? prefill;

  @override
  State<FoodEntryForm> createState() => _FoodEntryFormState();
}

class _FoodEntryFormState extends State<FoodEntryForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _unit = TextEditingController(text: 'g');
  final _kcal = TextEditingController();
  final _protein = TextEditingController();
  final _fat = TextEditingController();
  final _carbs = TextEditingController();
  final _fiber = TextEditingController();
  final _sugar = TextEditingController();
  final _sodium = TextEditingController();
  final _note = TextEditingController();
  final _amountFocus = FocusNode();
  final _skipUnit = FocusNode(skipTraversal: true);

  // Full-precision value behind a field the app filled in itself. While the
  // text is untouched the precise value is saved, not the rounded display.
  final Map<TextEditingController, (String, double)> _precise = {};

  late MealType _meal;
  late LogDay _day;
  late TimeOfDay _time;
  bool _remember = true;
  bool _saving = false;
  String? _presetId;

  /// Barcode of the product being entered; saved on the food preset.
  String? _barcode;
  bool _lookingUp = false;

  /// Reference serving for proportional scaling when the amount changes.
  Nutrition? _base;
  double _baseAmount = 0;

  AppState get _state => context.read<AppState>();
  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    final e = widget.existing;
    _day = widget.day;
    if (e != null) {
      final local = state.clock.local(e.eatenAt);
      _day = state.clock.dayOf(e.eatenAt);
      _time = TimeOfDay(hour: local.hour, minute: local.minute);
      _meal = e.meal;
      _note.text = e.note;
      _presetId = e.presetId;
      _fill(e.name, e.amount, e.unit, e.nutrition);
    } else {
      final local = state.clock.local(state.defaultInstant(_day));
      _time = TimeOfDay(hour: local.hour, minute: local.minute);
      _meal = widget.meal ?? MealType.forHour(local.hour);
      final p = widget.prefill;
      if (p != null) {
        _note.text = p.note;
        _presetId = p.presetId;
        _fill(p.name, p.amount, p.unit, p.nutrition);
      }
    }
  }

  @override
  void dispose() {
    for (final c in [
      _name, _amount, _unit, _kcal, _protein, _fat, _carbs, _fiber, _sugar,
      _sodium, _note,
    ]) {
      c.dispose();
    }
    _amountFocus.dispose();
    _skipUnit.dispose();
    super.dispose();
  }

  void _set(TextEditingController c, double? v, {int digits = 1}) {
    if (v == null) {
      c.text = '';
      _precise.remove(c);
    } else {
      c.text = fmt(v, digits: digits);
      _precise[c] = (c.text, v);
    }
  }

  double? _read(TextEditingController c) {
    final p = _precise[c];
    if (p != null && p.$1 == c.text) return p.$2;
    return Validation.parseNumber(c.text);
  }

  void _fill(String name, double amount, String unit, Nutrition n) {
    _name.text = name;
    _set(_amount, amount, digits: 2);
    _unit.text = unit;
    _base = n;
    _baseAmount = amount;
    _showNutrition(n);
  }

  void _showNutrition(Nutrition n) {
    _set(_kcal, n.calories);
    _set(_protein, n.protein);
    _set(_fat, n.fat);
    _set(_carbs, n.carbs);
    _set(_fiber, n.fiber);
    _set(_sugar, n.sugar);
    _set(_sodium, n.sodium, digits: 0);
  }

  void _usePreset(FoodPreset p) {
    setState(() {
      _presetId = p.id;
      _fill(p.name, p.servingAmount, p.servingUnit, p.nutrition);
    });
    _amountFocus.requestFocus();
    _amount.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _amount.text.length,
    );
  }

  /// Scan (or type) a barcode: a food saved before is used directly,
  /// otherwise Open Food Facts is asked. Nothing is saved until 儲存.
  Future<void> _scanBarcode() async {
    final code = await askBarcode(context, camera: context.read<FileIo>().canTakePhoto);
    if (code == null || !mounted) return;
    final known = _state.presetByBarcode(code);
    if (known != null) {
      _usePreset(known);
      showMessage(context, '已帶入你之前存的「${known.name}」');
      return;
    }
    setState(() => _lookingUp = true);
    try {
      final p = await context.read<BarcodeLookup>().find(code);
      if (!mounted) return;
      if (p == null) {
        setState(() {
          _barcode = code;
          _presetId = null;
        });
        showMessage(
          context,
          '食品資料庫裡沒有這個條碼（$code）。請手動輸入或用 AI 讀營養標示；存檔後下次掃描就會記得。',
        );
        return;
      }
      setState(() {
        _barcode = code;
        _presetId = null;
        _fill(p.name, p.amount, p.unit, p.nutrition);
      });
      showMessage(context, '已從 Open Food Facts 帶入，請核對包裝上的營養標示');
      _amountFocus.requestFocus();
    } on BarcodeLookupException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _lookingUp = false);
    }
  }

  /// Adds every food of a combo (after a preview) and closes the form.
  Future<void> _useCombo(MealCombo c) async {
    final added = await addMealCombo(context, c, day: _day, meal: _meal);
    if (added && mounted) Navigator.pop(context, true);
  }

  void _useRecent(FoodEntry e) {
    setState(() {
      _presetId = e.presetId;
      _fill(e.name, e.amount, e.unit, e.nutrition);
    });
  }

  /// Amount edited: scale every nutrient from the reference serving.
  void _amountChanged(String text) {
    final base = _base;
    final amount = Validation.parseNumber(text);
    if (base == null || amount == null || amount <= 0 || _baseAmount <= 0) {
      return;
    }
    setState(
      () => _showNutrition(NutritionCalc.rescale(base, _baseAmount, amount)),
    );
  }

  /// A nutrient edited by hand: the current values become the new reference.
  void _nutrientChanged(String _) {
    final n = _nutritionOrNull();
    final amount = Validation.parseNumber(_amount.text);
    if (n != null && amount != null && amount > 0) {
      _base = n;
      _baseAmount = amount;
    }
  }

  Nutrition? _nutritionOrNull() {
    final k = _read(_kcal), p = _read(_protein), f = _read(_fat), c = _read(_carbs);
    if (k == null || p == null || f == null || c == null) return null;
    return Nutrition(
      calories: k,
      protein: p,
      fat: f,
      carbs: c,
      fiber: _read(_fiber),
      sugar: _read(_sugar),
      sodium: _read(_sodium),
    );
  }

  void _estimateCalories() {
    final p = _read(_protein) ?? 0, f = _read(_fat) ?? 0, c = _read(_carbs) ?? 0;
    setState(() => _set(_kcal, NutritionCalc.energyFromMacros(p, f, c)));
    _nutrientChanged('');
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: _time);
    if (t != null) setState(() => _time = t);
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_form.currentState!.validate()) return;
    final n = _nutritionOrNull();
    final amount = _read(_amount);
    if (n == null || amount == null) return;
    setState(() => _saving = true);
    final state = _state;
    final at = state.clock.instantForLogDay(_day, _time.hour, _time.minute);
    try {
      final e = widget.existing;
      if (e != null) {
        await state.updateEntry(
          e.copyWith(
            eatenAt: at,
            meal: _meal,
            name: _name.text.trim(),
            amount: amount,
            unit: _unit.text.trim(),
            nutrition: n,
            note: _note.text.trim(),
          ),
        );
      } else {
        await state.addEntry(
          state.newEntry(
            day: _day,
            meal: _meal,
            name: _name.text.trim(),
            amount: amount,
            unit: _unit.text.trim(),
            nutrition: n,
            note: _note.text.trim(),
            presetId: _presetId,
            eatenAt: at,
          ),
          remember: _remember,
          barcode: _barcode,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (err) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, '儲存失敗：$err');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = Theme.of(context);
    final query = _name.text.trim();
    final matches = _isEdit || query.isEmpty
        ? const <FoodPreset>[]
        : state
              .searchPresets(query)
              .where((p) => p.name != query || _presetId != p.id)
              .take(5)
              .toList();
    final frequent = state.presets.take(8).toList();
    final recent = state.recentFoods(limit: 8);
    // Only on an untouched form: a combo writes its own entries.
    final combos = widget.prefill == null ? state.combos.take(8).toList() : const <MealCombo>[];

    return Scaffold(
      appBar: AppBar(
        // Shrinks instead of cutting off the date with large text.
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(_isEdit ? '修改飲食' : '新增飲食 · ${_day.label}'),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('儲存'),
            ),
          ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SegmentedButton<MealType>(
              showSelectedIcon: false,
              segments: [
                for (final m in MealType.values)
                  ButtonSegment(value: m, label: Text(m.label)),
              ],
              selected: {_meal},
              onSelectionChanged: (s) => setState(() => _meal = s.first),
            ),
            gap,
            if (!_isEdit && (combos.isNotEmpty || frequent.isNotEmpty || recent.isNotEmpty)) ...[
              if (combos.isNotEmpty)
                _QuickRow(
                  label: '組合',
                  children: [
                    for (final c in combos)
                      ActionChip(
                        avatar: const Icon(Icons.bookmark, size: 16),
                        label: Text(c.name),
                        onPressed: _saving ? null : () => _useCombo(c),
                      ),
                  ],
                ),
              if (frequent.isNotEmpty)
                _QuickRow(
                  label: '常用',
                  children: [
                    for (final p in frequent)
                      ActionChip(
                        avatar: p.favorite
                            ? const Icon(Icons.star, size: 16)
                            : null,
                        label: Text(p.name),
                        onPressed: () => _usePreset(p),
                      ),
                  ],
                ),
              if (recent.isNotEmpty)
                _QuickRow(
                  label: '最近',
                  children: [
                    for (final e in recent)
                      ActionChip(
                        label: Text('${e.name} ${fmt(e.amount)}${e.unit}'),
                        onPressed: () => _useRecent(e),
                      ),
                  ],
                ),
              const SizedBox(height: 4),
            ],
            TextFormField(
              controller: _name,
              autofocus: !_isEdit && widget.prefill == null,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: '食物名稱',
                hintText: '輸入「雞胸」可從食品庫帶入',
                suffixIcon: _isEdit
                    ? null
                    : _lookingUp
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton(
                        tooltip: '掃條碼',
                        onPressed: _scanBarcode,
                        icon: const Icon(Icons.qr_code_scanner),
                      ),
              ),
              validator: (v) => Validation.name(v, label: '食物名稱'),
              onChanged: (_) => setState(() => _presetId = null),
            ),
            if (matches.isNotEmpty)
              Card(
                margin: const EdgeInsets.only(top: 6),
                child: Column(
                  children: [
                    for (final p in matches)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          p.favorite ? Icons.star : Icons.restaurant_menu,
                          size: 20,
                        ),
                        title: Text(p.name),
                        subtitle: Text(
                          '${fmt(p.servingAmount)}${p.servingUnit} · '
                          '${fmt(p.nutrition.calories, digits: 0)} kcal · '
                          '蛋白 ${fmt(p.nutrition.protein)}g',
                        ),
                        onTap: () => _usePreset(p),
                      ),
                  ],
                ),
              ),
            gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: NumberField(
                    controller: _amount,
                    focusNode: _amountFocus,
                    label: '份量',
                    validator: Validation.amount,
                    onChanged: _amountChanged,
                    helper: _base == null ? null : '改份量會按比例換算營養',
                  ),
                ),
                gap,
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _unit,
                    focusNode: _skipUnit,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: '單位'),
                    validator: Validation.unit,
                  ),
                ),
              ],
            ),
            gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: NumberField(
                    controller: _kcal,
                    label: '熱量',
                    suffix: 'kcal',
                    validator: Validation.calories,
                    onChanged: _nutrientChanged,
                  ),
                ),
                gap,
                Expanded(
                  child: NumberField(
                    controller: _protein,
                    label: '蛋白質',
                    suffix: 'g',
                    validator: (v) => Validation.macro(v, '蛋白質'),
                    onChanged: _nutrientChanged,
                  ),
                ),
              ],
            ),
            gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: NumberField(
                    controller: _fat,
                    label: '脂肪',
                    suffix: 'g',
                    validator: (v) => Validation.macro(v, '脂肪'),
                    onChanged: _nutrientChanged,
                  ),
                ),
                gap,
                Expanded(
                  child: NumberField(
                    controller: _carbs,
                    label: '碳水',
                    suffix: 'g',
                    last: true,
                    validator: (v) => Validation.macro(v, '碳水'),
                    onChanged: _nutrientChanged,
                    onSubmitted: _save,
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _estimateCalories,
                icon: const Icon(Icons.calculate_outlined, size: 18),
                label: const Text('由營養素估算熱量（4／9／4）'),
              ),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              title: Text('纖維、糖、鈉、時間與備註', style: t.textTheme.bodyMedium),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: NumberField(
                        controller: _fiber,
                        label: '纖維',
                        suffix: 'g',
                        validator: (v) =>
                            Validation.macro(v, '纖維', required: false),
                      ),
                    ),
                    gap,
                    Expanded(
                      child: NumberField(
                        controller: _sugar,
                        label: '糖',
                        suffix: 'g',
                        validator: (v) =>
                            Validation.macro(v, '糖', required: false),
                      ),
                    ),
                    gap,
                    Expanded(
                      child: NumberField(
                        controller: _sodium,
                        label: '鈉',
                        suffix: 'mg',
                        validator: Validation.sodium,
                      ),
                    ),
                  ],
                ),
                gap,
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.schedule),
                  title: Text('時間 ${_time.format(context)}'),
                  subtitle: Text('紀錄日 ${_day.key}'),
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: _pickTime,
                ),
                TextFormField(
                  controller: _note,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: '備註'),
                  validator: Validation.note,
                ),
              ],
            ),
            if (!_isEdit)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _remember,
                onChanged: (v) => setState(() => _remember = v),
                title: const Text('記入食品庫'),
                subtitle: const Text('下次輸入名稱即可直接帶入，並累計使用次數'),
              ),
          ],
        ),
      ),
    );
  }
}

class _QuickRow extends StatelessWidget {
  const _QuickRow({required this.label, required this.children});
  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(width: 8),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final c in children)
                  Padding(padding: const EdgeInsets.only(right: 6), child: c),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
