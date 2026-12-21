import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../app/view_state.dart';
import '../../core/models/records.dart';
import '../../core/services/calculations.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import '../../widgets/fox_mascot.dart';
import '../analytics/week_card.dart';
import '../body_metrics/body_page.dart';
import '../food_tracking/food_page.dart';
import 'fox_lines.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.onOpenAi});

  final VoidCallback onOpenAi;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = Theme.of(context);
    final wide = isWide(context);
    final today = state.today;
    final body = state.body;
    final summary = state.summaryOn(today);
    final avg7 = body.weightAvg(7);
    final weekly = body.weeklyWeight.delta;
    final todayW = body.todayWeight;
    final name = state.profile.displayName.trim();
    final fox = foxLine(
      persona: state.settings.persona,
      hour: state.clock.local(state.now()).hour,
      entriesToday: state.entriesOn(today).length,
      calories: summary.calories.actual,
      calorieGoal: summary.calories.goal,
    );

    final stats = [
      StatTile(
        label: '今日體重',
        value: fmt(todayW?.value, digits: 2),
        unit: 'kg',
        caption: todayW == null
            ? (body.latestWeight == null
                  ? '今天尚未量測'
                  : '今天尚未量測 · 上次 ${fmt(body.latestWeight!.value)} kg')
            : (todayW.samples > 1 ? '${todayW.samples} 筆的平均' : '已記錄'),
        color: AppColors.weight,
        icon: Icons.monitor_weight_outlined,
      ),
      StatTile(
        label: '7 日平均體重',
        value: fmt(avg7.average, digits: 2),
        unit: 'kg',
        caption: avg7.average == null
            ? '近 7 天沒有量測'
            : '${avg7.measuredDays} 天有量測'
                  '${weekly == null ? '' : ' · 較前週 ${signed(weekly, digits: 2)}'}',
        color: AppColors.weight,
        icon: Icons.show_chart,
      ),
      StatTile(
        label: '體脂率',
        value: fmt(body.latestFat?.value),
        unit: '%',
        caption: body.latestFat == null
            ? '尚無量測'
            : '${body.latestFat!.day.label}'
                  '${body.fatMass == null ? '' : ' · 脂肪量 ${fmt(body.fatMass)} kg'}',
        color: AppColors.bodyFat,
        icon: Icons.water_drop_outlined,
      ),
      StatTile(
        label: 'BMI',
        value: fmt(body.bmi),
        caption: body.bmi == null
            ? (state.profile.heightCm == null ? '請到設定填寫身高' : '尚無體重')
            : BodyCalc.bmiBand(body.bmi!),
        icon: Icons.straighten,
      ),
    ];

    final intake = SectionCard(
      title: '今日攝取',
      trailing: TextButton(
        onPressed: () {
          context.read<ViewState>()
            ..foodDay = null
            ..tab = 1;
        },
        child: const Text('查看明細'),
      ),
      child: Column(
        children: [
          Row(
            children: [
              RingProgress(
                progress: summary.calories,
                color: AppColors.calories,
                size: wide ? 176 : 148,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      fmt(summary.total.calories, digits: 0),
                      style: t.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '/ ${fmt(summary.calories.goal, digits: 0)} kcal',
                      style: t.textTheme.bodySmall?.copyWith(
                        color: t.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summary.calories.ratio == null
                          ? '未設定熱量目標'
                          : '完成 ${fmt(summary.calories.ratio! * 100, digits: 0)}%',
                      style: t.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      summary.calories.isOver
                          ? '超出 ${fmt(summary.calories.over, digits: 0)} kcal'
                          : '剩餘 ${fmt(summary.calories.remaining, digits: 0)} kcal',
                      style: t.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: summary.calories.isOver
                            ? t.colorScheme.error
                            : AppColors.protein,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '超出量只是與你自訂目標的差值',
                      style: t.textTheme.bodySmall?.copyWith(
                        color: t.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          GoalBar(
            label: '蛋白質',
            progress: summary.protein,
            color: AppColors.protein,
          ),
          const SizedBox(height: 12),
          GoalBar(label: '脂肪', progress: summary.fat, color: AppColors.fat),
          const SizedBox(height: 12),
          GoalBar(label: '碳水', progress: summary.carbs, color: AppColors.carbs),
          const SizedBox(height: 4),
          Builder(
            builder: (context) {
              final now = state.week(), last = state.week(weeksAgo: 1);
              final (label, week) = now.average != null ? ('本週', now) : ('上週', last);
              return ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.calendar_view_week),
                title: Text(
                  week.average == null
                      ? '每週平均（記滿一天後開始計算）'
                      : '$label平均 ${fmt(week.average!.calories, digits: 0)} kcal／天'
                            '（${week.countedDays} 天）',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openWeek(context),
              );
            },
          ),
          Builder(
            builder: (context) {
              final moves = state.workoutsOn(today);
              final burned = state.burnedOn(today);
              return ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.fitness_center),
                title: Text(
                  moves.isEmpty
                      ? '今天還沒有運動紀錄'
                      : '今日運動 ${moves.length} 項'
                            '${burned > 0 ? ' · 消耗約 ${fmt(burned, digits: 0)} kcal' : ''}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.read<ViewState>().tab = 3,
              );
            },
          ),
        ],
      ),
    );

    final meals = SectionCard(
      title: '分餐合計',
      child: Column(
        children: [
          for (final m in MealType.values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    child: Text(m.label, style: t.textTheme.labelLarge),
                  ),
                  Expanded(
                    child: Text(
                      '蛋白 ${fmt(summary.byMeal[m]!.protein)} · '
                      '脂肪 ${fmt(summary.byMeal[m]!.fat)} · '
                      '碳水 ${fmt(summary.byMeal[m]!.carbs)}',
                      style: t.textTheme.bodySmall?.copyWith(
                        color: t.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Text(
                    '${fmt(summary.byMeal[m]!.calories, digits: 0)} kcal',
                    style: t.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );

    return PageBody(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '狐吃 · 今日',
                      style: t.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${today.year}/${today.label}'
                      '${name.isEmpty ? '' : '　$name'}',
                      style: t.textTheme.bodyMedium?.copyWith(
                        color: t.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (wide) ...[
                FilledButton.icon(
                  onPressed: () => openAddFood(context),
                  icon: const Icon(Icons.restaurant),
                  label: const Text('新增飲食'),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: () => openAddBody(context),
                  icon: const Icon(Icons.monitor_weight_outlined),
                  label: const Text('新增體重'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: onOpenAi,
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('AI 分析'),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FoxSays(text: fox.text, mood: fox.mood, size: wide ? 88 : 76),
        ),
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 720 ? 4 : 2;
            final w = (c.maxWidth - 12 * (cols - 1)) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [for (final s in stats) SizedBox(width: w, child: s)],
            );
          },
        ),
        gap,
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: intake),
              gap,
              Expanded(flex: 2, child: meals),
            ],
          )
        else ...[
          intake,
          gap,
          meals,
          const SizedBox(height: 72),
        ],
      ],
    );
  }
}
