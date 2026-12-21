import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../app/view_state.dart';
import '../../core/models/records.dart';
import '../../core/services/calculations.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import '../analytics/week_card.dart';
import 'food_entry_form.dart';
import 'meal_combos.dart';
import 'preset_library.dart';

/// Opens the add-food form for the day / meal the food page is showing.
Future<void> openAddFood(BuildContext context, {FoodPrefill? prefill}) {
  final state = context.read<AppState>();
  final view = context.read<ViewState>();
  return openForm<bool>(
    context,
    FoodEntryForm(
      day: view.foodDay ?? state.today,
      meal: view.mealFilter,
      prefill: prefill,
    ),
  );
}

class FoodPage extends StatefulWidget {
  const FoodPage({super.key});

  @override
  State<FoodPage> createState() => _FoodPageState();
}

class _FoodPageState extends State<FoodPage> {
  final _search = TextEditingController();
  bool _allDates = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _pickDay(AppState state, ViewState view, LogDay current) async {
    final today = state.today;
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(current.year, current.month, current.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year, today.month, today.day),
      helpText: '選擇紀錄日（可補登）',
    );
    if (picked != null) {
      final d = LogDay(picked.year, picked.month, picked.day);
      view.foodDay = d == today ? null : d;
    }
  }

  Future<void> _copy(
    AppState state,
    LogDay day,
    List<FoodEntry> sources,
    String what,
  ) async {
    if (sources.isEmpty) {
      showMessage(context, '$what沒有可複製的紀錄');
      return;
    }
    final meal = await showDialog<_CopyChoice>(
      context: context,
      builder: (_) => _CopyDialog(what: what, sources: sources, target: day),
    );
    if (meal == null) return;
    final n = await state.copyEntries(sources, day, meal: meal.meal);
    if (mounted) showMessage(context, '已複製 $n 筆到 ${day.label}');
  }

  Future<void> _entryAction(AppState state, FoodEntry e, String action) async {
    switch (action) {
      case 'edit':
        await openForm<bool>(
          context,
          FoodEntryForm(day: state.clock.dayOf(e.eatenAt), existing: e),
        );
      case 'copy':
        await openAddFood(context, prefill: FoodPrefill.fromEntry(e));
      case 'delete':
        if (await confirm(
          context,
          title: '刪除紀錄',
          message: '刪除「${e.name}」？',
          action: '刪除',
          destructive: true,
        )) {
          await state.deleteEntry(e.id);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final view = context.watch<ViewState>();
    final t = Theme.of(context);
    final today = state.today;
    final day = view.foodDay ?? today;
    final dayEntries = state.entriesOn(day);
    final summary = DaySummary.of(dayEntries, state.settings.goals);
    final q = _search.text.trim().toLowerCase();
    final filter = view.mealFilter;

    bool matches(FoodEntry e) =>
        (filter == null || e.meal == filter) &&
        (q.isEmpty ||
            e.name.toLowerCase().contains(q) ||
            e.note.toLowerCase().contains(q));

    final searchingAll = _allDates && q.isNotEmpty;
    final shown = searchingAll
        ? (state.entries.where(matches).toList()
            ..sort((a, b) => b.eatenAt.compareTo(a.eatenAt)))
        : dayEntries.where(matches).toList();

    return PageBody(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '前一天',
              onPressed: () => view.foodDay = day.addDays(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: TextButton.icon(
                onPressed: () => _pickDay(state, view, day),
                icon: const Icon(Icons.event, size: 18),
                label: Text(
                  day == today ? '今天 ${day.label}' : '${day.year}/${day.label}',
                  style: t.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: '後一天',
              onPressed: day >= today
                  ? null
                  : () {
                      final next = day.addDays(1);
                      view.foodDay = next == today ? null : next;
                    },
              icon: const Icon(Icons.chevron_right),
            ),
            PopupMenuButton<String>(
              tooltip: '更多',
              onSelected: (v) {
                switch (v) {
                  case 'yesterday':
                    _copy(state, day, state.previousDayEntries(day), '前一天');
                  case 'lastMeal':
                    _copy(
                      state,
                      day,
                      state.lastMealBefore(state.defaultInstant(day)),
                      '上一餐',
                    );
                  case 'combos':
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MealCombosPage(day: day, meal: filter),
                      ),
                    );
                  case 'library':
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const PresetLibraryPage(),
                      ),
                    );
                  case 'week':
                    openWeek(context);
                  case 'today':
                    view.foodDay = null;
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'yesterday',
                  child: ListTile(
                    leading: Icon(Icons.copy_all),
                    title: Text('複製前一天'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'lastMeal',
                  child: ListTile(
                    leading: Icon(Icons.restaurant),
                    title: Text('複製上一餐'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'combos',
                  child: ListTile(
                    leading: Icon(Icons.bookmarks_outlined),
                    title: Text('常吃組合'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'week',
                  child: ListTile(
                    leading: Icon(Icons.calendar_view_week),
                    title: Text('每週平均'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'library',
                  child: ListTile(
                    leading: Icon(Icons.kitchen_outlined),
                    title: Text('食品庫'),
                  ),
                ),
                if (day != today)
                  const PopupMenuItem(
                    value: 'today',
                    child: ListTile(
                      leading: Icon(Icons.today),
                      title: Text('回到今天'),
                    ),
                  ),
              ],
            ),
          ],
        ),
        SectionCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: EvenGrid.figures(
            children: [
              _Total('熱量', summary.calories, 'kcal', AppColors.calories, 0),
              _Total('蛋白質', summary.protein, 'g', AppColors.protein, 1),
              _Total('脂肪', summary.fat, 'g', AppColors.fat, 1),
              _Total('碳水', summary.carbs, 'g', AppColors.carbs, 1),
            ],
          ),
        ),
        gap,
        TextField(
          controller: _search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: '搜尋食物或備註',
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () => setState(_search.clear),
                  ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        // Wrap (not a horizontal scroller) so every filter stays visible on a
        // narrow phone.
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: const Text('全部'),
              selected: filter == null,
              onSelected: (_) => view.mealFilter = null,
            ),
            for (final m in MealType.values)
              ChoiceChip(
                label: Text(m.label),
                selected: filter == m,
                onSelected: (_) => view.mealFilter = filter == m ? null : m,
              ),
            // Only matters while searching, so it does not take a row before.
            if (q.isNotEmpty)
              FilterChip(
                label: const Text('搜尋所有日期'),
                selected: _allDates,
                onSelected: (v) => setState(() => _allDates = v),
              ),
          ],
        ),
        gap,
        if (isWide(context))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: () => openAddFood(context),
                icon: const Icon(Icons.add),
                label: const Text('新增飲食'),
              ),
            ),
          ),
        if (shown.isEmpty)
          SectionCard(
            child: EmptyHint(
              icon: Icons.ramen_dining_outlined,
              text: q.isNotEmpty || filter != null
                  ? '沒有符合條件的紀錄'
                  : '這一天還沒有飲食紀錄。\n可新增、複製前一天或上一餐，或加入常吃組合。',
            ),
          )
        else if (searchingAll)
          SectionCard(
            title: '所有日期 · ${shown.length} 筆',
            padding: const EdgeInsets.fromLTRB(16, 16, 4, 8),
            child: Column(
              children: [
                for (final e in shown.take(200))
                  _EntryTile(
                    entry: e,
                    prefix: '${state.clock.dayOf(e.eatenAt).key} ${e.meal.label}',
                    onAction: (a) => _entryAction(state, e, a),
                  ),
                if (shown.length > 200)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text('僅顯示最新 200 筆，請縮小搜尋條件'),
                  ),
              ],
            ),
          )
        else
          for (final m in MealType.values)
            if (shown.any((e) => e.meal == m))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SectionCard(
                  title: m.label,
                  trailing: Padding(
                    // The card is tight on the right for the ⋮ buttons.
                    padding: const EdgeInsets.only(left: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${fmt(summary.byMeal[m]!.calories, digits: 0)} kcal',
                          style: t.textTheme.labelLarge?.copyWith(
                            color: t.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        // The whole meal, even while a search hides part of it.
                        if (dayEntries.where((e) => e.meal == m).length > 1)
                          IconButton(
                            tooltip: '把${m.label}存成常吃組合',
                            icon: const Icon(Icons.bookmark_add_outlined),
                            onPressed: () => saveMealAsCombo(
                              context,
                              dayEntries.where((e) => e.meal == m).toList(),
                            ),
                          )
                        else
                          const SizedBox(width: 12),
                      ],
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 16, 4, 8),
                  child: Column(
                    children: [
                      for (final e in shown.where((e) => e.meal == m))
                        _EntryTile(
                          entry: e,
                          prefix: state.clock.timeLabel(e.eatenAt),
                          onAction: (a) => _entryAction(state, e, a),
                        ),
                    ],
                  ),
                ),
              ),
        if (!isWide(context)) const SizedBox(height: 12),
      ],
    );
  }
}

class _Total extends StatelessWidget {
  const _Total(this.label, this.p, this.unit, this.color, this.digits);
  final String label;
  final GoalProgress p;
  final String unit;
  final Color color;
  final int digits;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: t.textTheme.labelMedium?.copyWith(color: AppColors.text(context, color))),
        Text.rich(
          TextSpan(
            text: fmt(p.actual, digits: digits),
            style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            children: [
              TextSpan(
                text: ' / ${fmt(p.goal, digits: digits)} $unit',
                style: t.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
        Text(
          p.ratio == null
              ? '未設定目標'
              : p.isOver
              ? '超出 ${fmt(p.over, digits: digits)}'
              : '剩餘 ${fmt(p.remaining, digits: digits)}',
          style: t.textTheme.bodySmall?.copyWith(
            color: p.isOver ? t.colorScheme.error : muted,
          ),
        ),
      ],
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.prefix,
    required this.onAction,
  });

  final FoodEntry entry;
  final String prefix;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final n = entry.nutrition;
    final muted = t.colorScheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => onAction('edit'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.name,
                    style: t.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '$prefix · ${fmt(entry.amount)}${entry.unit} · '
                    '蛋白 ${fmt(n.protein)} 脂肪 ${fmt(n.fat)} 碳水 ${fmt(n.carbs)}'
                    '${entry.note.isEmpty ? '' : '\n${entry.note}'}',
                    style: t.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
            Text(
              fmt(n.calories, digits: 0),
              style: t.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(' kcal', style: t.textTheme.bodySmall?.copyWith(color: muted)),
            PopupMenuButton<String>(
              tooltip: '紀錄操作',
              onSelected: onAction,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('修改')),
                PopupMenuItem(value: 'copy', child: Text('複製一筆')),
                PopupMenuItem(value: 'delete', child: Text('刪除')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CopyChoice {
  const _CopyChoice(this.meal);
  final MealType? meal;
}

/// Preview before a batch copy: count, totals, target day and meal choice.
class _CopyDialog extends StatefulWidget {
  const _CopyDialog({
    required this.what,
    required this.sources,
    required this.target,
  });

  final String what;
  final List<FoodEntry> sources;
  final LogDay target;

  @override
  State<_CopyDialog> createState() => _CopyDialogState();
}

class _CopyDialogState extends State<_CopyDialog> {
  MealType? _meal;

  @override
  Widget build(BuildContext context) {
    final total = NutritionCalc.total(widget.sources);
    return AlertDialog(
      title: Text('複製${widget.what}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '共 ${widget.sources.length} 筆，合計 ${fmt(total.calories, digits: 0)} kcal'
              '（蛋白 ${fmt(total.protein)}、脂肪 ${fmt(total.fat)}、碳水 ${fmt(total.carbs)}）\n'
              '複製到：${widget.target.label}',
            ),
            const SizedBox(height: 8),
            Text(
              widget.sources.map((e) => e.name).join('、'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<MealType?>(
              initialValue: _meal,
              decoration: const InputDecoration(labelText: '餐別'),
              items: [
                const DropdownMenuItem(value: null, child: Text('保留原餐別')),
                for (final m in MealType.values)
                  DropdownMenuItem(value: m, child: Text('全部歸到${m.label}')),
              ],
              onChanged: (v) => setState(() => _meal = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _CopyChoice(_meal)),
          child: const Text('複製'),
        ),
      ],
    );
  }
}
