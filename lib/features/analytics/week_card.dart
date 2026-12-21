import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../core/services/validation.dart';
import '../../core/services/week_report.dart';
import '../../widgets/common.dart';

/// Opens the weekly averages on their own page.
Future<void> openWeek(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('每週平均')),
      body: const SafeArea(child: PageBody(children: [WeekCard(title: null)])),
    ),
  ),
);

/// Monday–Sunday averages with week-by-week browsing.
class WeekCard extends StatefulWidget {
  const WeekCard({super.key, this.title = '每週平均'});

  /// Null on its own page, where the app bar already says it.
  final String? title;

  @override
  State<WeekCard> createState() => _WeekCardState();
}

class _WeekCardState extends State<WeekCard> {
  /// 0 = this week, 1 = last week…
  int _back = 0;
  bool _includeToday = false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final small = t.textTheme.bodySmall?.copyWith(color: muted);
    final goals = state.settings.goals;
    final week = state.week(weeksAgo: _back, includeToday: _includeToday);
    final before = state.week(weeksAgo: _back + 1);
    final avg = week.average, prev = before.average;
    final first = state.firstRecordDay;
    final todayTotal = week.todayTotal;

    String diff(double? now, double? then, {int digits = 0}) {
      if (now == null || then == null) return '';
      final d = now - then;
      final same = double.parse(d.toStringAsFixed(digits)) == 0;
      return same ? ' · 與前週相同' : ' · 較前週 ${signed(d, digits: digits)}';
    }

    final title = switch (_back) {
      0 => '本週',
      1 => '上週',
      _ => '$_back 週前',
    };

    return SectionCard(
      title: widget.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '前一週',
                onPressed: first == null || week.start <= first ? null : () => setState(() => _back++),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  '$title ${week.start.shortLabel}–${week.end.shortLabel}',
                  textAlign: TextAlign.center,
                  style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: '後一週',
                onPressed: _back == 0 ? null : () => setState(() => _back--),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _FigureGrid(
            children: [
              Figure(
                label: '平均每日熱量',
                value: fmt(avg?.calories, digits: 0),
                unit: 'kcal',
                caption: '目標 ${fmt(goals.calories, digits: 0)}${diff(avg?.calories, prev?.calories)}',
              ),
              Figure(
                label: '平均蛋白質',
                value: fmt(avg?.protein),
                unit: 'g',
                caption: '目標 ${fmt(goals.protein)}${diff(avg?.protein, prev?.protein)}',
              ),
              Figure(
                label: '平均脂肪',
                value: fmt(avg?.fat),
                unit: 'g',
                caption: '目標 ${fmt(goals.fat)}${diff(avg?.fat, prev?.fat)}',
              ),
              Figure(
                label: '平均碳水',
                value: fmt(avg?.carbs),
                unit: 'g',
                caption: '目標 ${fmt(goals.carbs)}${diff(avg?.carbs, prev?.carbs)}',
              ),
            ],
          ),
          const SizedBox(height: 12),
          _CalorieBars(week: week, goal: goals.calories),
          const SizedBox(height: 6),
          Text(
            '${week.countedDays} 天的平均；沒有紀錄的日子不算，也不當成 0。',
            style: small,
          ),
          if (todayTotal != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    _includeToday
                        ? '已把今天到目前的 ${fmt(todayTotal.calories, digits: 0)} kcal 算進去。'
                        : '今天到目前 ${fmt(todayTotal.calories, digits: 0)} kcal，還沒結束所以先不算。',
                    style: small,
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('含今天'),
                  selected: _includeToday,
                  onSelected: (v) => setState(() => _includeToday = v),
                ),
              ],
            ),
          const Divider(height: 24),
          _FigureGrid(
            children: [
              Figure(
                label: '平均體重',
                value: fmt(week.weight.average, digits: 2),
                unit: 'kg',
                caption: '${week.weight.measuredDays} 天有量測'
                    '${diff(week.weight.average, before.weight.average, digits: 2)}',
              ),
              Figure(
                label: '運動',
                value: '${week.workouts.length}',
                unit: '項',
                caption: week.workouts.isEmpty
                    ? '這週沒有紀錄'
                    : [
                        '約 ${fmt(week.workoutMinutes, digits: 0)} 分鐘',
                        if (week.burned > 0) '消耗約 ${fmt(week.burned, digits: 0)} kcal',
                      ].join(' · '),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Figures in equal columns, so numbers line up between rows: two on a phone,
/// four on a wide window, one when large text needs the room.
class _FigureGrid extends StatelessWidget {
  const _FigureGrid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final em = MediaQuery.textScalerOf(context).scale(12);
      final columns = switch (box.maxWidth / em) {
        >= 56 => 4,
        >= 22 => 2,
        _ => 1,
      };
      return Wrap(
        spacing: 12,
        runSpacing: 10,
        children: [
          for (final c in children)
            SizedBox(width: ((box.maxWidth - 12 * (columns - 1)) / columns).floorToDouble(), child: c),
        ],
      );
    },
  );
}

/// A labelled number with a caption, e.g. "7 日平均體重 70.5 kg".
class Figure extends StatelessWidget {
  const Figure({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    required this.caption,
  });

  final String label, value, unit, caption;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: t.textTheme.labelMedium?.copyWith(color: muted)),
        Text.rich(
          TextSpan(
            text: value,
            style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            children: [
              TextSpan(
                text: ' $unit',
                style: t.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
        Text(caption, style: t.textTheme.bodySmall?.copyWith(color: muted)),
      ],
    );
  }
}

class _CalorieBars extends StatelessWidget {
  const _CalorieBars({required this.week, required this.goal});
  final WeekReport week;
  final double goal;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final labelStyle = t.textTheme.labelSmall?.copyWith(color: muted);
    final window = week.window;
    final peak = window.days.fold(
      goal,
      (m, d) => math.max(m, d.nutrition?.calories ?? 0),
    );
    return SizedBox(
      height: 200,
      child: BarChart(
        BarChartData(
          maxY: peak <= 0 ? 100 : peak * 1.15,
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              if (goal > 0)
                HorizontalLine(
                  y: goal,
                  color: muted.withValues(alpha: 0.7),
                  strokeWidth: 1,
                  dashArray: [6, 4],
                ),
            ],
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: const AxisTitles(),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                getTitlesWidget: (v, _) {
                  final d = window.days[v.toInt()];
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${d.day.shortLabel}\n'
                      '${d.nutrition == null ? (d.day > week.today ? '—' : '無紀錄') : fmt(d.nutrition!.calories, digits: 0)}',
                      textAlign: TextAlign.center,
                      style: labelStyle,
                    ),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < window.days.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: window.days[i].nutrition?.calories ?? 0,
                    width: 22,
                    borderRadius: BorderRadius.circular(6),
                    // Faded while not part of the average (today, still running).
                    color: (goal > 0 && (window.days[i].nutrition?.calories ?? 0) > goal
                            ? t.colorScheme.error
                            : AppColors.calories)
                        .withValues(alpha: week.counts(window.days[i]) ? 1 : 0.4),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
