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
import 'week_card.dart';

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
                return Figure(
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
        const WeekCard(),
        if (!isWide(context)) const SizedBox(height: 24),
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
    final color = AppColors.text(context, this.color);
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
                getTitlesWidget: (v, meta) => SideTitleWidget(
                  meta: meta,
                  space: 6,
                  // Keeps the last date inside the card.
                  fitInside: SideTitleFitInsideData.fromTitleMeta(meta, distanceFromEdge: 0),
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
