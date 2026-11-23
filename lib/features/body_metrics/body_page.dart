import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../core/models/records.dart';
import '../../core/services/calculations.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';

Future<void> openAddBody(
  BuildContext context, {
  double? weightKg,
  double? bodyFatPct,
  String note = '',
  String source = 'manual',
  String? aiAnalysisId,
}) => openForm<bool>(
  context,
  BodyMetricForm(
    weightKg: weightKg,
    bodyFatPct: bodyFatPct,
    note: note,
    source: source,
    aiAnalysisId: aiAnalysisId,
  ),
);

class BodyPage extends StatelessWidget {
  const BodyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = Theme.of(context);
    final body = state.body;
    final height = state.profile.heightCm;
    final bmi = body.bmi;

    // Newest first, grouped by log day.
    final byDay = <LogDay, List<BodyMetric>>{};
    for (final m in state.metrics.reversed) {
      byDay.putIfAbsent(state.clock.dayOf(m.measuredAt), () => []).add(m);
    }
    final weightMean = {for (final d in body.weightDaily) d.day: d};

    return PageBody(
      children: [
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 720 ? 4 : 2;
            final w = (c.maxWidth - 12 * (cols - 1)) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final tile in [
                  StatTile(
                    label: '最近體重',
                    value: fmt(body.latestWeight?.value),
                    unit: 'kg',
                    caption: body.latestWeight?.day.label,
                    color: AppColors.weight,
                    icon: Icons.monitor_weight_outlined,
                  ),
                  StatTile(
                    label: '最近體脂率',
                    value: fmt(body.latestFat?.value),
                    unit: '%',
                    caption: body.latestFat == null ? '尚無量測' : body.latestFat!.day.label,
                    color: AppColors.bodyFat,
                    icon: Icons.water_drop_outlined,
                  ),
                  StatTile(
                    label: 'BMI',
                    value: fmt(bmi),
                    caption: bmi == null
                        ? (height == null ? '請到設定填寫身高' : '尚無體重')
                        : BodyCalc.bmiBand(bmi),
                    icon: Icons.straighten,
                  ),
                  StatTile(
                    label: '脂肪量',
                    value: fmt(body.fatMass),
                    unit: 'kg',
                    caption: '體重 × 量測體脂率',
                    icon: Icons.pie_chart_outline,
                  ),
                ])
                  SizedBox(width: w, child: tile),
              ],
            );
          },
        ),
        gap,
        if (isWide(context))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: () => openAddBody(context),
                icon: const Icon(Icons.add),
                label: const Text('新增體重／體脂'),
              ),
            ),
          ),
        SectionCard(
          title: '量測紀錄',
          padding: const EdgeInsets.fromLTRB(16, 16, 4, 8),
          child: byDay.isEmpty
              ? const EmptyHint(
                  icon: Icons.monitor_weight_outlined,
                  text: '還沒有體態紀錄。\n體脂率請輸入體脂計或報告上的量測值。',
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final e in byDay.entries.take(120)) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 2),
                        child: Text(
                          '${e.key.year}/${e.key.label}'
                          '${(weightMean[e.key]?.samples ?? 0) > 1 ? '　當日平均 ${fmt(weightMean[e.key]!.value, digits: 2)} kg（${weightMean[e.key]!.samples} 筆）' : ''}',
                          style: t.textTheme.labelLarge?.copyWith(
                            color: t.colorScheme.primary,
                          ),
                        ),
                      ),
                      for (final m in e.value)
                        _MetricTile(metric: m, height: height),
                    ],
                  ],
                ),
        ),
        if (!isWide(context)) const SizedBox(height: 72),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.metric, required this.height});
  final BodyMetric metric;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final t = Theme.of(context);
    final m = metric;
    final bmi = BodyCalc.bmi(m.weightKg, height);
    final fat = BodyCalc.fatMass(m.weightKg, m.bodyFatPct);
    final details = [
      state.clock.timeLabel(m.measuredAt),
      if (bmi != null) 'BMI ${fmt(bmi)}',
      if (fat != null) '脂肪量 ${fmt(fat)} kg',
      if (m.source == 'ai_report') '報告讀取',
      if (m.note.isNotEmpty) m.note,
    ].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => openForm<bool>(context, BodyMetricForm(existing: m)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      if (m.weightKg != null) '${fmt(m.weightKg, digits: 2)} kg',
                      if (m.bodyFatPct != null) '體脂 ${fmt(m.bodyFatPct)}%',
                    ].join('　'),
                    style: t.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    details,
                    style: t.textTheme.bodySmall?.copyWith(
                      color: t.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: '紀錄操作',
              onSelected: (v) async {
                if (v == 'edit') {
                  openForm<bool>(context, BodyMetricForm(existing: m));
                } else if (await confirm(
                  context,
                  title: '刪除紀錄',
                  message: '刪除這筆量測？',
                  action: '刪除',
                  destructive: true,
                )) {
                  await state.deleteMetric(m.id);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('修改')),
                PopupMenuItem(value: 'delete', child: Text('刪除')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class BodyMetricForm extends StatefulWidget {
  const BodyMetricForm({
    super.key,
    this.existing,
    this.weightKg,
    this.bodyFatPct,
    this.note = '',
    this.source = 'manual',
    this.aiAnalysisId,
  });

  final BodyMetric? existing;
  final double? weightKg;
  final double? bodyFatPct;
  final String note;
  final String source;
  final String? aiAnalysisId;

  @override
  State<BodyMetricForm> createState() => _BodyMetricFormState();
}

class _BodyMetricFormState extends State<BodyMetricForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _weight, _fat, _note;
  late LogDay _day;
  late TimeOfDay _time;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    final e = widget.existing;
    final at = e?.measuredAt ?? state.now();
    final local = state.clock.local(at);
    _day = state.clock.dayOf(at);
    _time = TimeOfDay(hour: local.hour, minute: local.minute);
    String n(double? v) => v == null ? '' : fmt(v, digits: 2);
    _weight = TextEditingController(text: n(e?.weightKg ?? widget.weightKg));
    _fat = TextEditingController(text: n(e?.bodyFatPct ?? widget.bodyFatPct));
    _note = TextEditingController(text: e?.note ?? widget.note);
  }

  @override
  void dispose() {
    _weight.dispose();
    _fat.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final today = context.read<AppState>().today;
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(_day.year, _day.month, _day.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year, today.month, today.day),
    );
    if (d != null) setState(() => _day = LogDay(d.year, d.month, d.day));
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: _time);
    if (t != null) setState(() => _time = t);
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final state = context.read<AppState>();
    final w = Validation.parseNumber(_weight.text);
    final f = Validation.parseNumber(_fat.text);
    final at = state.clock.instantForLogDay(_day, _time.hour, _time.minute);
    if (at.isAfter(state.now().add(const Duration(minutes: 5)))) {
      showMessage(context, '量測時間不可在未來');
      return;
    }
    setState(() => _saving = true);
    try {
      final e = widget.existing;
      if (e == null) {
        await state.addMetric(
          measuredAt: at,
          weightKg: w,
          bodyFatPct: f,
          note: _note.text.trim(),
          source: widget.source,
          aiAnalysisId: widget.aiAnalysisId,
        );
      } else {
        await state.updateMetric(
          e.copyWith(
            measuredAt: at,
            weightKg: () => w,
            bodyFatPct: () => f,
            note: _note.text.trim(),
          ),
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
    final w = Validation.parseNumber(_weight.text);
    final f = Validation.parseNumber(_fat.text);
    final bmi = BodyCalc.bmi(w, state.profile.heightCm);
    final fatMass = BodyCalc.fatMass(w, f);
    String? pair(String? _) => Validation.bodyPair(_weight.text, _fat.text);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? '新增體重／體脂' : '修改量測'),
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
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.source == 'ai_report' && widget.existing == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  '以下數值由 AI 從報告讀出，請對照原報告確認或修改後再儲存。',
                  style: TextStyle(color: Theme.of(context).colorScheme.primary),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: NumberField(
                    controller: _weight,
                    label: '體重',
                    suffix: 'kg',
                    autofocus: widget.existing == null,
                    validator: (v) =>
                        pair(v) ?? Validation.weight(v, required: false),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                gap,
                Expanded(
                  child: NumberField(
                    controller: _fat,
                    label: '體脂率（量測值）',
                    suffix: '%',
                    last: true,
                    validator: (v) =>
                        pair(v) ?? Validation.bodyFat(v, required: false),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: _save,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              [
                'BMI ${fmt(bmi)}${bmi == null ? '' : '（${BodyCalc.bmiBand(bmi)}）'}',
                '脂肪量 ${fmt(fatMass)} kg',
              ].join('　'),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            gap,
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDay,
                    icon: const Icon(Icons.event, size: 18),
                    label: Text('${_day.year}/${_day.label}'),
                  ),
                ),
                gap,
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickTime,
                    icon: const Icon(Icons.schedule, size: 18),
                    label: Text(_time.format(context)),
                  ),
                ),
              ],
            ),
            gap,
            TextFormField(
              controller: _note,
              decoration: const InputDecoration(labelText: '備註（例如：晨起空腹）'),
              validator: Validation.note,
            ),
          ],
        ),
      ),
    );
  }
}
