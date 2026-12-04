import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/workout.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import 'workout_ai.dart';

String? _range(String? raw, String label, double max, {bool whole = false}) {
  if (raw == null || raw.trim().isEmpty) return null;
  final v = Validation.parseNumber(raw);
  if (v == null) return '$label必須是數字';
  if (v < 0) return '$label不可小於 0';
  if (v > max) return '$label不可大於 ${fmt(max)}';
  if (whole && v != v.roundToDouble()) return '$label必須是整數';
  return null;
}

String _txt(num? v) => v == null ? '' : fmt(v, digits: 2, dash: '');

/// Reviews and saves workouts: drafts read from photos, a plan's exercises,
/// a new manual entry, or (with [existing]) one saved workout to edit.
/// Pops true when something was saved or deleted.
class WorkoutEditPage extends StatefulWidget {
  const WorkoutEditPage({
    super.key,
    required this.drafts,
    required this.day,
    this.title = '新增運動',
    this.notes = '',
    this.source = 'manual',
    this.aiAnalysisId,
    this.existing,
  });

  factory WorkoutEditPage.edit(Workout w, LogDay day) => WorkoutEditPage(
    title: '編輯運動',
    day: day,
    existing: w,
    drafts: [
      WorkoutDraft(
        name: w.name,
        kind: w.kind,
        durationMin: w.durationMin,
        distanceKm: w.distanceKm,
        calories: w.calories,
        sets: w.sets,
        reps: w.reps,
        weightKg: w.weightKg,
        note: w.note,
      ),
    ],
  );

  final List<WorkoutDraft> drafts;
  final LogDay day;
  final String title;

  /// The model's own remarks (photo reading), shown above the drafts.
  final String notes;
  final String source;
  final String? aiAnalysisId;
  final Workout? existing;

  @override
  State<WorkoutEditPage> createState() => _WorkoutEditPageState();
}

class _WorkoutEditPageState extends State<WorkoutEditPage> {
  final _form = GlobalKey<FormState>();
  late final List<WorkoutDraft> _drafts = widget.drafts.isEmpty
      ? [WorkoutDraft(name: '')]
      : widget.drafts;
  bool _saving = false;

  bool get _many => widget.existing == null && _drafts.length > 1;

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final chosen = [for (final d in _drafts) if (d.include || !_many) d..tidy()];
    if (chosen.isEmpty) {
      showMessage(context, '請至少勾選一項');
      return;
    }
    setState(() => _saving = true);
    final state = context.read<AppState>();
    try {
      final ex = widget.existing;
      if (ex != null) {
        final d = chosen.single;
        await state.updateWorkout(
          ex.copyWith(
            name: d.name.trim(),
            kind: d.kind,
            durationMin: () => d.durationMin,
            distanceKm: () => d.distanceKm,
            calories: () => d.calories,
            sets: () => d.sets,
            reps: () => d.reps,
            weightKg: () => d.weightKg,
            note: d.note.trim(),
          ),
        );
      } else {
        final base = state.defaultInstant(widget.day);
        await state.addWorkouts([
          for (var i = 0; i < chosen.length; i++)
            state.newWorkout(
              day: widget.day,
              // Keeps the listed order within the day.
              doneAt: base.add(Duration(milliseconds: i)),
              kind: chosen[i].kind,
              name: chosen[i].name.trim(),
              durationMin: chosen[i].durationMin,
              distanceKm: chosen[i].distanceKm,
              calories: chosen[i].calories,
              sets: chosen[i].sets,
              reps: chosen[i].reps,
              weightKg: chosen[i].weightKg,
              note: chosen[i].note.trim(),
              source: widget.source,
              aiAnalysisId: widget.aiAnalysisId,
            ),
        ]);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, '儲存失敗：$e');
      }
    }
  }

  Future<void> _delete() async {
    final ex = widget.existing!;
    final ok = await confirm(
      context,
      title: '刪除這筆運動？',
      message: '「${ex.name}」會被刪除。',
      action: '刪除',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await context.read<AppState>().deleteWorkout(ex.id);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (widget.existing != null)
            IconButton(
              tooltip: '刪除',
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            if (widget.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text('AI 說明：${widget.notes}', style: t.textTheme.bodySmall?.copyWith(color: muted)),
              ),
            if (widget.source == 'ai_photo')
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(
                  '以下是 AI 讀到的內容，請核對後再儲存；按「儲存」前不會記錄。',
                  style: t.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
            for (final d in _drafts)
              WorkoutDraftEditor(
                key: ObjectKey(d),
                draft: d,
                selectable: _many,
                onChanged: () => setState(() {}),
                onRemove: widget.existing == null && _drafts.length > 1
                    ? () => setState(() => _drafts.remove(d))
                    : null,
              ),
            if (widget.existing == null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _drafts.add(WorkoutDraft(name: ''))),
                  icon: const Icon(Icons.add),
                  label: const Text('再加一項'),
                ),
              ),
            const SizedBox(height: 4),
            Text(
              '消耗熱量是估計值，只做紀錄參考，不會自動加進每日熱量目標。',
              style: t.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check),
              label: Text(_many ? '儲存勾選的項目' : '儲存'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Edits one draft in place. Strength shows sets / reps / weight, cardio
/// shows time / distance; both have kcal with an optional estimate.
class WorkoutDraftEditor extends StatefulWidget {
  const WorkoutDraftEditor({
    super.key,
    required this.draft,
    this.selectable = false,
    this.onChanged,
    this.onRemove,
    this.forPlan = false,
  });

  /// Editing a plan item: no distance, kcal or note (the plan has its own).
  final bool forPlan;
  final WorkoutDraft draft;
  final bool selectable;
  final VoidCallback? onChanged;
  final VoidCallback? onRemove;

  @override
  State<WorkoutDraftEditor> createState() => _WorkoutDraftEditorState();
}

class _WorkoutDraftEditorState extends State<WorkoutDraftEditor> {
  WorkoutDraft get d => widget.draft;
  late final _name = TextEditingController(text: d.name);
  late final _sets = TextEditingController(text: _txt(d.sets));
  late final _reps = TextEditingController(text: _txt(d.reps));
  late final _weight = TextEditingController(text: _txt(d.weightKg));
  late final _minutes = TextEditingController(text: _txt(d.durationMin));
  late final _km = TextEditingController(text: _txt(d.distanceKm));
  late final _kcal = TextEditingController(text: _txt(d.calories));
  late final _note = TextEditingController(text: d.note);

  @override
  void dispose() {
    for (final c in [_name, _sets, _reps, _weight, _minutes, _km, _kcal, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _estimate() {
    final kg = context.read<AppState>().latestWeightKg;
    final v = WorkoutCalc.estimateKcal(
      kind: d.kind,
      durationMin: d.durationMin,
      sets: d.sets,
      bodyWeightKg: kg,
    );
    if (v == null) {
      showMessage(
        context,
        kg == null ? '要先記一筆體重才能估算' : (d.kind == WorkoutKind.strength ? '請先填組數或時間' : '請先填時間'),
      );
      return;
    }
    setState(() {
      d.calories = v;
      _kcal.text = _txt(v);
    });
    showMessage(context, '依體重 ${fmt(kg)} kg 粗估 ${fmt(v, digits: 0)} kcal，可自行修改');
  }

  Widget _num(
    TextEditingController c,
    String label,
    String? suffix,
    double max,
    void Function(double?) set, {
    bool whole = false,
  }) => SizedBox(
    width: 104,
    child: NumberField(
      controller: c,
      label: label,
      suffix: suffix,
      validator: (v) => _range(v, label, max, whole: whole),
      onChanged: (v) {
        set(Validation.parseNumber(v));
        widget.onChanged?.call();
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final strength = d.kind == WorkoutKind.strength;
    final cardio = d.kind == WorkoutKind.cardio;
    final recent = context.read<AppState>().recentWorkoutNames();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (widget.selectable)
                  Checkbox(
                    value: d.include,
                    onChanged: (v) {
                      setState(() => d.include = v ?? false);
                      widget.onChanged?.call();
                    },
                  ),
                Expanded(
                  child: TextFormField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: '運動名稱', hintText: '例如：跑步機、深蹲、坐姿推胸'),
                    validator: (v) => (d.include || !widget.selectable)
                        ? Validation.name(v, label: '運動名稱', max: 80)
                        : null,
                    onChanged: (v) => d.name = v,
                  ),
                ),
                if (widget.onRemove != null)
                  IconButton(tooltip: '移除這項', onPressed: widget.onRemove, icon: const Icon(Icons.close)),
              ],
            ),
            if (d.name.isEmpty && recent.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final w in recent.take(6))
                      ActionChip(
                        label: Text(w.name),
                        onPressed: () => setState(() {
                          d
                            ..name = w.name
                            ..kind = w.kind
                            ..sets = w.sets
                            ..reps = w.reps
                            ..weightKg = w.weightKg;
                          _name.text = w.name;
                          _sets.text = _txt(w.sets);
                          _reps.text = _txt(w.reps);
                          _weight.text = _txt(w.weightKg);
                        }),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            SegmentedButton<WorkoutKind>(
              segments: [
                for (final k in WorkoutKind.values) ButtonSegment(value: k, label: Text(k.label)),
              ],
              selected: {d.kind},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => d.kind = s.first),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 10,
              children: [
                if (!cardio) ...[
                  _num(_sets, '組數', '組', WorkoutLimits.sets.toDouble(), (v) => d.sets = v?.round(), whole: true),
                  _num(_reps, '每組次數', '下', WorkoutLimits.reps.toDouble(), (v) => d.reps = v?.round(), whole: true),
                  _num(_weight, '重量', 'kg', WorkoutLimits.kg, (v) => d.weightKg = v),
                ],
                _num(_minutes, strength ? '時間（選填）' : '時間', '分', WorkoutLimits.minutes, (v) => d.durationMin = v),
                if (!strength && !widget.forPlan) _num(_km, '距離', 'km', WorkoutLimits.km, (v) => d.distanceKm = v),
                if (!widget.forPlan) _num(_kcal, '消耗', 'kcal', WorkoutLimits.kcal, (v) => d.calories = v),
              ],
            ),
            if (!widget.forPlan) Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _note,
                    decoration: const InputDecoration(labelText: '備註（選填）'),
                    validator: Validation.note,
                    onChanged: (v) => d.note = v,
                  ),
                ),
                TextButton.icon(
                  onPressed: _estimate,
                  icon: const Icon(Icons.calculate_outlined, size: 18),
                  label: const Text('估算消耗'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
