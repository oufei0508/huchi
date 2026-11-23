import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../core/services/calculations.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';

class AnalyticsPage extends StatefulWidget {
  const AnalyticsPage({super.key});

  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage> {
  int _range = 30;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final body = state.body;
    final today = state.today;
    final window = state.nutritionWindow();
    final avg = window.recordedAverage;
    final goals = state.settings.goals;
    final weekly = body.weeklyWeight;
    final trend = body.weightTrend(_range);

    Widget avgRow(String label, WindowAverage Function(int) pick, String unit) =>
        Wrap(
          spacing: 20,
          runSpacing: 8,
          children: [
            for (final n in const [7, 14, 30])
              () {
                final w = pick(n);
                return _Figure(
                  label: '$n 日平均$label',
                  value: fmt(w.average, digits: 2),
                  unit: unit,
                  caption: '${w.measuredDays}/$n 天有量測',
                );
              }(),
          ],
        );

    return PageBody(
      children: [
        SectionCard(
          title: '體重趨勢',
          trailing: SegmentedButton<int>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(value: 30, label: Text('30天')),
              ButtonSegment(value: 90, label: Text('90天')),
              ButtonSegment(value: 365, label: Text('1年')),
            ],
            selected: {_range},
            onSelectionChanged: (s) => setState(() => _range = s.first),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              avgRow('體重', body.weightAvg, 'kg'),
              const SizedBox(height: 10),
              Text(
                '週比較：近 7 天 ${fmt(weekly.current.average, digits: 2)} kg，'
                '前 7 天 ${fmt(weekly.previous.average, digits: 2)} kg'
                '${weekly.delta == null ? '（資料不足）' : '，變化 ${signed(weekly.delta!, digits: 2)} kg'}',
                style: t.textTheme.bodyMedium,
              ),
              Text(
                '近 $_range 天趨勢：${TrendCalc.describe(trend)}',
                style: t.textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              _TrendChart(
                daily: body.weightDaily,
                today: today,
                range: _range,
                color: AppColors.weight,
                unit: 'kg',
                showRolling: true,
              ),
              const SizedBox(height: 6),
              Text(
                '點＝每日平均（同日多筆先平均），線＝7 日平均。缺測日不補零也不沿用前值。',
                style: t.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
        gap,
        SectionCard(
          title: '體脂率趨勢（量測值）',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              avgRow('體脂', body.fatAvg, '%'),
              const SizedBox(height: 12),
              _TrendChart(
                daily: body.fatDaily,
                today: today,
                range: _range,
                color: AppColors.bodyFat,
                unit: '%',
                showRolling: false,
              ),
            ],
          ),
        ),
        gap,
        SectionCard(
          title: '近 7 日營養',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 20,
                runSpacing: 8,
                children: [
                  _Figure(
                    label: '記錄日平均熱量',
                    value: fmt(avg?.calories, digits: 0),
                    unit: 'kcal',
                    caption: '目標 ${fmt(goals.calories, digits: 0)}',
                  ),
                  _Figure(
                    label: '平均蛋白質',
                    value: fmt(avg?.protein),
                    unit: 'g',
                    caption: '目標 ${fmt(goals.protein)}',
                  ),
                  _Figure(
                    label: '平均脂肪',
                    value: fmt(avg?.fat),
                    unit: 'g',
                    caption: '目標 ${fmt(goals.fat)}',
                  ),
                  _Figure(
                    label: '平均碳水',
                    value: fmt(avg?.carbs),
                    unit: 'g',
                    caption: '目標 ${fmt(goals.carbs)}',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _CalorieBars(window: window, goal: goals.calories),
              const SizedBox(height: 6),
              Text(
                '近 7 天有 ${window.recordedDays} 天有紀錄；平均只計入有紀錄的日子，'
                '沒有紀錄的日子不當成 0。',
                style: t.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
        if (!isWide(context)) const SizedBox(height: 24),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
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

class _TrendChart extends StatelessWidget {
  const _TrendChart({
    required this.daily,
    required this.today,
    required this.range,
    required this.color,
    required this.unit,
    required this.showRolling,
  });

  final List<DayValue> daily;
  final LogDay today;
  final int range;
  final Color color;
  final String unit;
  final bool showRolling;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final first = today.addDays(-(range - 1));
    final pts = daily.where((d) => d.day >= first && d.day <= today).toList();
    if (pts.isEmpty) {
      return const SizedBox(
        height: 120,
        child: EmptyHint(icon: Icons.show_chart, text: '這段期間沒有量測資料'),
      );
    }
    double x(LogDay d) => d.difference(first).toDouble();
    final rolling = showRolling
        ? TrendCalc.rolling(daily, 7).where((d) => d.day >= first && d.day <= today)
        : const <DayValue>[];
    final values = [...pts.map((p) => p.value), ...rolling.map((p) => p.value)];
    final lo = values.reduce(math.min), hi = values.reduce(math.max);
    final pad = math.max((hi - lo) * 0.15, 0.5);
    final muted = t.colorScheme.onSurfaceVariant;
    final labelStyle = t.textTheme.labelSmall?.copyWith(color: muted);

    return SizedBox(
      height: 220,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: (range - 1).toDouble(),
          minY: lo - pad,
          maxY: hi + pad,
          gridData: FlGridData(
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(
              color: t.colorScheme.outlineVariant.withValues(alpha: 0.4),
              strokeWidth: 1,
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                getTitlesWidget: (v, meta) => v == meta.min || v == meta.max
                    ? const SizedBox.shrink()
                    : Text(fmt(v), style: labelStyle),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: math.max(1, (range / 5).floorToDouble()),
                getTitlesWidget: (v, meta) => Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    first.addDays(v.round()).shortLabel,
                    style: labelStyle,
                  ),
                ),
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (final p in pts) FlSpot(x(p.day), p.value)],
              color: color.withValues(alpha: showRolling ? 0.35 : 1),
              barWidth: showRolling ? 1 : 2.5,
              dotData: FlDotData(
                getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                  radius: 3,
                  color: color,
                  strokeWidth: 0,
                ),
              ),
            ),
            if (rolling.isNotEmpty)
              LineChartBarData(
                spots: [for (final p in rolling) FlSpot(x(p.day), p.value)],
                color: color,
                barWidth: 3,
                isCurved: true,
                preventCurveOverShooting: true,
                dotData: const FlDotData(show: false),
              ),
          ],
        ),
      ),
    );
  }
}

class _CalorieBars extends StatelessWidget {
  const _CalorieBars({required this.window, required this.goal});
  final NutritionWindow window;
  final double goal;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final labelStyle = t.textTheme.labelSmall?.copyWith(color: muted);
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
                      '${d.nutrition == null ? '無紀錄' : fmt(d.nutrition!.calories, digits: 0)}',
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
                    color:
                        goal > 0 &&
                            (window.days[i].nutrition?.calories ?? 0) > goal
                        ? t.colorScheme.error
                        : AppColors.calories,
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
