import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/records.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';

/// Local food library (FoodPreset): search, favourites, edit, delete.
class PresetLibraryPage extends StatefulWidget {
  const PresetLibraryPage({super.key});

  @override
  State<PresetLibraryPage> createState() => _PresetLibraryPageState();
}

class _PresetLibraryPageState extends State<PresetLibraryPage> {
  String _query = '';
  bool _favoritesOnly = false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final list = state.searchPresets(_query, favoritesOnly: _favoritesOnly);
    return Scaffold(
      appBar: AppBar(title: const Text('食品庫')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openForm<bool>(context, const PresetForm()),
        icon: const Icon(Icons.add),
        label: const Text('新增食品'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: '搜尋食品名稱',
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('只看常用'),
                  selected: _favoritesOnly,
                  onSelected: (v) => setState(() => _favoritesOnly = v),
                ),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const EmptyHint(
                    icon: Icons.kitchen_outlined,
                    text: '還沒有符合的食品。\n新增飲食時開啟「記入食品庫」會自動累積。',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 96),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(indent: 16),
                    itemBuilder: (context, i) {
                      final p = list[i];
                      final n = p.nutrition;
                      return ListTile(
                        leading: IconButton(
                          tooltip: p.favorite ? '取消常用' : '設為常用',
                          icon: Icon(
                            p.favorite ? Icons.star : Icons.star_border,
                            color: p.favorite ? Colors.amber.shade700 : null,
                          ),
                          onPressed: () => state.savePreset(
                            p.copyWith(favorite: !p.favorite),
                          ),
                        ),
                        title: Text(p.name),
                        subtitle: Text(
                          '${fmt(p.servingAmount)}${p.servingUnit} · '
                          '${fmt(n.calories, digits: 0)} kcal · 蛋白 ${fmt(n.protein)} · '
                          '脂肪 ${fmt(n.fat)} · 碳水 ${fmt(n.carbs)}\n'
                          '使用 ${p.usageCount} 次',
                        ),
                        isThreeLine: true,
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) async {
                            if (v == 'edit') {
                              openForm<bool>(context, PresetForm(existing: p));
                            } else if (await confirm(
                              context,
                              title: '刪除食品',
                              message: '從食品庫刪除「${p.name}」？已記錄的飲食不受影響。',
                              action: '刪除',
                              destructive: true,
                            )) {
                              await state.deletePreset(p.id);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('修改')),
                            PopupMenuItem(value: 'delete', child: Text('刪除')),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class PresetForm extends StatefulWidget {
  const PresetForm({super.key, this.existing});
  final FoodPreset? existing;

  @override
  State<PresetForm> createState() => _PresetFormState();
}

class _PresetFormState extends State<PresetForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _amount = _num(widget.existing?.servingAmount ?? 100, 2);
  late final _unit = TextEditingController(
    text: widget.existing?.servingUnit ?? 'g',
  );
  late final _kcal = _num(widget.existing?.nutrition.calories);
  late final _protein = _num(widget.existing?.nutrition.protein);
  late final _fat = _num(widget.existing?.nutrition.fat);
  late final _carbs = _num(widget.existing?.nutrition.carbs);
  late final _fiber = _num(widget.existing?.nutrition.fiber);
  late final _sugar = _num(widget.existing?.nutrition.sugar);
  late final _sodium = _num(widget.existing?.nutrition.sodium);

  static TextEditingController _num(double? v, [int digits = 2]) =>
      TextEditingController(text: v == null ? '' : fmt(v, digits: digits));

  @override
  void dispose() {
    for (final c in [
      _name, _amount, _unit, _kcal, _protein, _fat, _carbs, _fiber, _sugar,
      _sodium,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final state = context.read<AppState>();
    double v(TextEditingController c) => Validation.parseNumber(c.text)!;
    final n = Nutrition(
      calories: v(_kcal),
      protein: v(_protein),
      fat: v(_fat),
      carbs: v(_carbs),
      fiber: Validation.parseNumber(_fiber.text),
      sugar: Validation.parseNumber(_sugar.text),
      sodium: Validation.parseNumber(_sodium.text),
    );
    final e = widget.existing;
    if (e == null) {
      await state.savePreset(
        state.newPreset(
          name: _name.text.trim(),
          servingAmount: v(_amount),
          servingUnit: _unit.text.trim(),
          nutrition: n,
        ),
        isNew: true,
      );
    } else {
      await state.savePreset(
        e.copyWith(
          name: _name.text.trim(),
          servingAmount: v(_amount),
          servingUnit: _unit.text.trim(),
          nutrition: n,
        ),
      );
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    Widget row(List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) gap,
            Expanded(child: children[i]),
          ],
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? '新增食品' : '修改食品'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: _save, child: const Text('儲存')),
          ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: '食品名稱'),
              validator: (v) => Validation.name(v, label: '食品名稱'),
            ),
            gap,
            row([
              NumberField(
                controller: _amount,
                label: '每份份量',
                validator: Validation.amount,
              ),
              TextFormField(
                controller: _unit,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '單位'),
                validator: Validation.unit,
              ),
            ]),
            row([
              NumberField(
                controller: _kcal,
                label: '熱量',
                suffix: 'kcal',
                validator: Validation.calories,
              ),
              NumberField(
                controller: _protein,
                label: '蛋白質',
                suffix: 'g',
                validator: (v) => Validation.macro(v, '蛋白質'),
              ),
            ]),
            row([
              NumberField(
                controller: _fat,
                label: '脂肪',
                suffix: 'g',
                validator: (v) => Validation.macro(v, '脂肪'),
              ),
              NumberField(
                controller: _carbs,
                label: '碳水',
                suffix: 'g',
                validator: (v) => Validation.macro(v, '碳水'),
              ),
            ]),
            row([
              NumberField(
                controller: _fiber,
                label: '纖維',
                suffix: 'g',
                validator: (v) => Validation.macro(v, '纖維', required: false),
              ),
              NumberField(
                controller: _sugar,
                label: '糖',
                suffix: 'g',
                validator: (v) => Validation.macro(v, '糖', required: false),
              ),
              NumberField(
                controller: _sodium,
                label: '鈉',
                suffix: 'mg',
                last: true,
                validator: Validation.sodium,
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
