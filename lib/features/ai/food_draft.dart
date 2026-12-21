import 'package:flutter/material.dart';

import '../../app/app_state.dart';
import '../../core/models/app_settings.dart';
import '../../core/models/records.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import 'ai_provider.dart';

/// Writes a reviewed draft as normal food entries (all or none) and marks
/// the analysis as confirmed.
Future<void> saveFoodDraft(
  AppState state, {
  required List<FoodEstimate> items,
  required AiAnalysis record,
  required LogDay day,
  required MealType meal,
}) async {
  final at = state.defaultInstant(day);
  await state.addEntries([
    for (final (i, d) in items.indexed)
      state.newEntry(
        day: day,
        meal: meal,
        name: d.name,
        amount: d.amount,
        unit: d.unit,
        nutrition: Nutrition(calories: d.calories, protein: d.protein, fat: d.fat, carbs: d.carbs),
        note: 'AI 估算（${AiProviderKind.labelFor(record.provider)}）',
        aiAnalysisId: record.id,
        eatenAt: at.add(Duration(milliseconds: i)),
      ),
  ]);
  await state.resolveAnalysis(record, AiStatus.confirmed);
}

/// The reviewable list of an unconfirmed analysis: edit or remove each food
/// and choose the meal. [items] is edited in place.
class FoodDraftEditor extends StatelessWidget {
  const FoodDraftEditor({
    super.key,
    required this.items,
    required this.notes,
    required this.meal,
    required this.onMeal,
    required this.onChanged,
  });

  final List<FoodEstimate> items;
  final String notes;

  /// Null: chosen from the current time.
  final MealType? meal;
  final ValueChanged<MealType?> onMeal;
  final VoidCallback onChanged;

  Future<void> _edit(BuildContext context, FoodEstimate item) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _EstimateDialog(item: item),
    );
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'AI 估算可能有誤。請逐項檢查、點選修改，按「確認寫入」後才會成為正式飲食紀錄。',
          style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.primary),
        ),
        for (final d in items)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${d.name}　${fmt(d.amount)}${d.unit}'),
            subtitle: Text(
              '${fmt(d.calories, digits: 0)} kcal · 蛋白 ${fmt(d.protein)} · '
              '脂肪 ${fmt(d.fat)} · 碳水 ${fmt(d.carbs)}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '修改',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _edit(context, d),
                ),
                IconButton(
                  tooltip: '移除',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    items.remove(d);
                    onChanged();
                  },
                ),
              ],
            ),
            onTap: () => _edit(context, d),
          ),
        if (notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '說明：$notes',
              style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: 16),
        DropdownButtonFormField<MealType?>(
          initialValue: meal,
          decoration: const InputDecoration(labelText: '寫入餐別'),
          items: [
            const DropdownMenuItem(value: null, child: Text('依目前時間自動判斷')),
            for (final m in MealType.values) DropdownMenuItem(value: m, child: Text(m.label)),
          ],
          onChanged: onMeal,
        ),
      ],
    );
  }
}

class _EstimateDialog extends StatefulWidget {
  const _EstimateDialog({required this.item});
  final FoodEstimate item;

  @override
  State<_EstimateDialog> createState() => _EstimateDialogState();
}

class _EstimateDialogState extends State<_EstimateDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item.name);
  late final _amount = _c(widget.item.amount);
  late final _unit = TextEditingController(text: widget.item.unit);
  late final _kcal = _c(widget.item.calories);
  late final _p = _c(widget.item.protein);
  late final _f = _c(widget.item.fat);
  late final _carb = _c(widget.item.carbs);

  static TextEditingController _c(double v) =>
      TextEditingController(text: fmt(v, digits: 2));

  @override
  void dispose() {
    for (final c in [_name, _amount, _unit, _kcal, _p, _f, _carb]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    if (!_form.currentState!.validate()) return;
    double v(TextEditingController c) => Validation.parseNumber(c.text)!;
    widget.item
      ..name = _name.text.trim()
      ..amount = v(_amount)
      ..unit = _unit.text.trim()
      ..calories = v(_kcal)
      ..protein = v(_p)
      ..fat = v(_f)
      ..carbs = v(_carb);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    Widget pair(Widget a, Widget b) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Expanded(child: a), gap, Expanded(child: b)],
      ),
    );
    return AlertDialog(
      title: const Text('修改估算'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: '食物名稱'),
                  validator: (v) => Validation.name(v, label: '食物名稱'),
                ),
                pair(
                  NumberField(
                    controller: _amount,
                    label: '份量',
                    validator: Validation.amount,
                  ),
                  TextFormField(
                    controller: _unit,
                    decoration: const InputDecoration(labelText: '單位'),
                    validator: Validation.unit,
                  ),
                ),
                pair(
                  NumberField(
                    controller: _kcal,
                    label: '熱量',
                    suffix: 'kcal',
                    validator: Validation.calories,
                  ),
                  NumberField(
                    controller: _p,
                    label: '蛋白質',
                    suffix: 'g',
                    validator: (v) => Validation.macro(v, '蛋白質'),
                  ),
                ),
                pair(
                  NumberField(
                    controller: _f,
                    label: '脂肪',
                    suffix: 'g',
                    validator: (v) => Validation.macro(v, '脂肪'),
                  ),
                  NumberField(
                    controller: _carb,
                    label: '碳水',
                    suffix: 'g',
                    last: true,
                    validator: (v) => Validation.macro(v, '碳水'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _apply, child: const Text('套用')),
      ],
    );
  }
}
