import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/records.dart';
import '../../core/models/workout.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/file_io.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import '../../widgets/fox_mascot.dart';
import '../ai/ai_provider.dart';
import 'plan_pages.dart';
import 'workout_ai.dart';
import 'workout_form.dart';

Future<bool?> openAddWorkout(BuildContext context, {List<WorkoutDraft> drafts = const []}) =>
    Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => WorkoutEditPage(day: context.read<AppState>().today, drafts: drafts),
      ),
    );

/// 「運動」 tab: today's total, quick ways to log, and recent workouts.
class WorkoutPage extends StatelessWidget {
  const WorkoutPage({super.key});

  static const historyDays = 30;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final today = state.today;
    final todays = state.workoutsOn(today);
    final minutes = todays.fold<double>(
      0,
      (s, w) => s + (WorkoutCalc.minutes(w.kind, w.durationMin, w.sets) ?? 0),
    );
    final burned = state.burnedOn(today);

    final days = <LogDay, List<Workout>>{};
    final since = state.clock.startOf(today.addDays(-(historyDays - 1)));
    for (final w in state.workouts.reversed) {
      if (w.doneAt.isBefore(since)) break;
      days.putIfAbsent(state.clock.dayOf(w.doneAt), () => []).add(w);
    }

    return PageBody(
      children: [
        SectionCard(
          title: '今天的運動',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (todays.isEmpty)
                FoxSays(
                  mood: FoxMood.gentle,
                  text: PersonaAvatar.of(context).fill('今天還沒動喔。運動完拍一下器材的結算畫面，{self}幫你記。'),
                )
              else
                Wrap(
                  spacing: 24,
                  runSpacing: 8,
                  children: [
                    StatTile(label: '項目', value: '${todays.length}'),
                    StatTile(label: '時間（約）', value: fmt(minutes, digits: 0), unit: '分鐘'),
                    StatTile(label: '消耗', value: burned > 0 ? fmt(burned, digits: 0) : '—', unit: 'kcal'),
                  ],
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const WorkoutPhotoPage()),
                    ),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('拍照記錄'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => openAddWorkout(context),
                    icon: const Icon(Icons.add),
                    label: const Text('手動新增'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const PlanListPage()),
                    ),
                    icon: const Icon(Icons.fitness_center),
                    label: Text(state.plans.isEmpty ? '訓練菜單' : '訓練菜單（${state.plans.length}）'),
                  ),
                ],
              ),
            ],
          ),
        ),
        gap,
        if (days.isEmpty)
          const EmptyHint(icon: Icons.directions_run, text: '最近 30 天沒有運動紀錄')
        else
          for (final e in days.entries)
            SectionCard(
              title: e.key == today ? '今天' : '${e.key.year}/${e.key.label}',
              trailing: Text(
                _dayTotal(e.value),
                style: t.textTheme.bodySmall?.copyWith(color: muted),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Column(
                children: [
                  for (final w in e.value.reversed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(_icon(w.kind)),
                      title: Text(w.name),
                      subtitle: w.detail.isEmpty && w.note.isEmpty
                          ? null
                          : Text([if (w.detail.isNotEmpty) w.detail, if (w.note.isNotEmpty) w.note].join(' · ')),
                      trailing: w.calories == null ? null : Text('${fmt(w.calories, digits: 0)} kcal'),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<bool>(builder: (_) => WorkoutEditPage.edit(w, e.key)),
                      ),
                    ),
                ],
              ),
            ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Text(
            '消耗熱量是機器顯示或估計的數字，只做紀錄參考，不會自動加進每日熱量目標（目標已依你的活動量計算）。',
            style: t.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ),
      ],
    );
  }

  static String _dayTotal(List<Workout> ws) {
    final kcal = ws.fold<double>(0, (s, w) => s + (w.calories ?? 0));
    return ['${ws.length} 項', if (kcal > 0) '${fmt(kcal, digits: 0)} kcal'].join(' · ');
  }

  static IconData _icon(WorkoutKind k) => switch (k) {
    WorkoutKind.cardio => Icons.directions_run,
    WorkoutKind.strength => Icons.fitness_center,
    WorkoutKind.other => Icons.sports_gymnastics,
  };
}

/// Photo of a machine's summary screen or of the equipment → drafts to check.
class WorkoutPhotoPage extends StatefulWidget {
  const WorkoutPhotoPage({super.key});

  @override
  State<WorkoutPhotoPage> createState() => _WorkoutPhotoPageState();
}

class _WorkoutPhotoPageState extends State<WorkoutPhotoPage> {
  final List<PickedFile> _photos = [];
  final _hint = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _hint.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    if (_photos.isEmpty) {
      showMessage(context, '請先拍照或選照片');
      return;
    }
    final state = context.read<AppState>();
    final ai = selectedAi(context);
    setState(() => _busy = true);
    try {
      final images = toAiImages(_photos);
      final r = await WorkoutAi.readPhotos(ai.provider, model: ai.model, images: images, hint: _hint.text);
      final record = await state.recordAnalysis(
        kind: AiKind.workoutPhoto,
        provider: ai.provider.id,
        model: ai.provider.lastModelUsed ?? (ai.model.isEmpty ? 'default' : ai.model),
        inputText: _hint.text.trim(),
        imageSha256: imagesSha256(images),
        resultJson: jsonEncode({
          'items': [for (final i in r.items) i.toJson()],
          'notes': r.notes,
        }),
      );
      if (!mounted) return;
      if (r.items.isEmpty) {
        await state.resolveAnalysis(record, AiStatus.discarded);
        if (mounted) showMessage(context, r.notes.isEmpty ? '照片裡沒看到運動資訊' : r.notes);
        return;
      }
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => WorkoutEditPage(
            title: '確認運動紀錄',
            day: state.today,
            drafts: r.items,
            notes: r.notes,
            source: 'ai_photo',
            aiAnalysisId: record.id,
          ),
        ),
      );
      await state.resolveAnalysis(record, saved == true ? AiStatus.confirmed : AiStatus.discarded);
      if (saved == true && mounted) Navigator.pop(context);
    } on AiException catch (e) {
      if (mounted) showMessage(context, '${ai.label}：${e.message}');
    } catch (e) {
      if (mounted) showMessage(context, '發生錯誤：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('拍照記錄運動')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(
            '・跑步機、飛輪、划船機等：拍運動結束的總結畫面，會讀出時間、距離、消耗。\n'
            '・重訓器材：拍器材或動作，會認出名稱；組數、次數、重量可寫在下面或稍後填。',
            style: t.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          PhotoPickerRow(photos: _photos, enabled: !_busy, onChanged: () => setState(() {})),
          const SizedBox(height: 8),
          TextField(
            controller: _hint,
            enabled: !_busy,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: '補充（選填）',
              hintText: '例如：4 組、每組 12 下、30 公斤',
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy || _photos.isEmpty ? null : _read,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome),
            label: Text(_busy ? '讀取中…' : '開始讀取'),
          ),
          const SizedBox(height: 8),
          Text(
            '使用「${selectedAi(context).label}」。照片只送去讀取，不會儲存；讀到的結果要你確認後才會記錄。',
            style: t.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}
