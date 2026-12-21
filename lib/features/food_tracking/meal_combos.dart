import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/meal_combo.dart';
import '../../core/models/records.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';

String _itemsLine(MealCombo c) =>
    [for (final i in c.items) '${i.name} ${fmt(i.amount)}${i.unit}'].join('、');

/// Asks for a name and saves the foods of one meal as a combo.
Future<void> saveMealAsCombo(BuildContext context, List<FoodEntry> entries) async {
  final state = context.read<AppState>();
  if (entries.length > MealCombo.maxItems) {
    showMessage(context, '一個組合最多 ${MealCombo.maxItems} 項');
    return;
  }
  final joined = entries.map((e) => e.name).join('＋');
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(
      title: '存成常吃組合',
      action: '儲存',
      initial: joined.length > MealCombo.maxName ? joined.substring(0, MealCombo.maxName) : joined,
      info: '包含 ${entries.length} 項：${entries.map((e) => e.name).join('、')}',
      warning: (n) => state.comboNamed(n) == null ? null : '已有同名組合，儲存會取代它',
    ),
  );
  if (name == null) return;
  await state.saveCombo(name, [for (final e in entries) ComboItem.fromEntry(e)]);
  if (context.mounted) showMessage(context, '已存成「$name」，新增飲食時可一鍵帶入');
}

/// Shows what will be added, lets the user choose the meal, then writes all
/// foods of [combo]. Returns true when entries were written.
Future<bool> addMealCombo(
  BuildContext context,
  MealCombo combo, {
  required LogDay day,
  MealType? meal,
}) async {
  final state = context.read<AppState>();
  final chosen = await showDialog<MealType>(
    context: context,
    builder: (_) => _AddDialog(
      combo: combo,
      day: day,
      meal: meal ?? MealType.forHour(state.clock.local(state.defaultInstant(day)).hour),
    ),
  );
  if (chosen == null) return false;
  final n = await state.useCombo(combo, day: day, meal: chosen);
  if (context.mounted) showMessage(context, '已加入 $n 筆到 ${day.label} ${chosen.label}');
  return true;
}

/// All combos: tap to add, menu to rename or delete.
class MealCombosPage extends StatelessWidget {
  const MealCombosPage({super.key, required this.day, this.meal});

  final LogDay day;
  final MealType? meal;

  Future<void> _rename(BuildContext context, MealCombo c) async {
    final state = context.read<AppState>();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        title: '改名',
        action: '儲存',
        initial: c.name,
        blocked: (n) {
          final same = state.comboNamed(n);
          return same != null && same.id != c.id ? '已經有這個名稱' : null;
        },
      ),
    );
    if (name != null) await state.renameCombo(c, name);
  }

  Future<void> _delete(BuildContext context, MealCombo c) async {
    final state = context.read<AppState>();
    final ok = await confirm(
      context,
      title: '刪除組合',
      message: '刪除「${c.name}」？已經記錄的飲食不受影響。',
      action: '刪除',
      destructive: true,
    );
    if (ok) await state.deleteCombo(c.id);
  }

  @override
  Widget build(BuildContext context) {
    final combos = context.watch<AppState>().combos;
    return Scaffold(
      appBar: AppBar(title: Text('常吃組合 · 加到 ${day.label}')),
      body: PageBody(
        maxWidth: 820,
        children: [
          if (combos.isEmpty)
            const SectionCard(
              child: EmptyHint(
                icon: Icons.bookmark_add_outlined,
                text: '還沒有組合。\n在飲食頁某一餐的標題旁按書籤圖示，就能把那一餐整組存起來。',
              ),
            ),
          for (final c in combos)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                  title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    '${fmt(c.total.calories, digits: 0)} kcal · 蛋白 ${fmt(c.total.protein)} g\n${_itemsLine(c)}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () async {
                    if (await addMealCombo(context, c, day: day, meal: meal) && context.mounted) {
                      Navigator.pop(context);
                    }
                  },
                  trailing: PopupMenuButton<String>(
                    tooltip: '組合操作',
                    onSelected: (v) => v == 'rename' ? _rename(context, c) : _delete(context, c),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'rename', child: Text('改名')),
                      PopupMenuItem(value: 'delete', child: Text('刪除')),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AddDialog extends StatefulWidget {
  const _AddDialog({required this.combo, required this.day, required this.meal});
  final MealCombo combo;
  final LogDay day;
  final MealType meal;

  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  late MealType _meal = widget.meal;

  @override
  Widget build(BuildContext context) {
    final c = widget.combo;
    final total = c.total;
    return AlertDialog(
      title: Text(c.name),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final i in c.items)
              Text('・${i.name} ${fmt(i.amount)}${i.unit}　${fmt(i.nutrition.calories, digits: 0)} kcal'),
            const SizedBox(height: 8),
            Text(
              '合計 ${fmt(total.calories, digits: 0)} kcal（蛋白 ${fmt(total.protein)}、'
              '脂肪 ${fmt(total.fat)}、碳水 ${fmt(total.carbs)}）',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<MealType>(
              initialValue: _meal,
              decoration: InputDecoration(labelText: '加到 ${widget.day.label} 的'),
              items: [
                for (final m in MealType.values) DropdownMenuItem(value: m, child: Text(m.label)),
              ],
              onChanged: (v) => setState(() => _meal = v ?? _meal),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _meal),
          child: Text('加入 ${c.items.length} 項'),
        ),
      ],
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.action,
    required this.initial,
    this.info,
    this.warning,
    this.blocked,
  });

  final String title;
  final String action;
  final String initial;
  final String? info;

  /// Shown under the field but does not stop saving.
  final String? Function(String name)? warning;

  /// An error that stops saving.
  final String? Function(String name)? blocked;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  // Selected, so typing replaces the suggestion.
  late final _name = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final n = _name.text.trim();
    final error = Validation.name(n, max: MealCombo.maxName) ?? widget.blocked?.call(n);
    if (error != null) {
      setState(() => _error = error);
    } else {
      Navigator.pop(context, n);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: MealCombo.maxName,
            decoration: InputDecoration(
              labelText: '組合名稱',
              errorText: _error,
              helperText: widget.warning?.call(_name.text),
              helperMaxLines: 2,
            ),
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _submit(),
          ),
          if (widget.info != null) ...[
            const SizedBox(height: 8),
            Text(
              widget.info!,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
      FilledButton(onPressed: _submit, child: Text(widget.action)),
    ],
  );
}
