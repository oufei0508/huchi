import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/app_settings.dart';
import '../../core/models/records.dart';
import '../../core/models/workout.dart';
import '../../core/services/file_io.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import '../../widgets/fox_mascot.dart';
import '../ai/ai_provider.dart';
import 'workout_ai.dart';
import 'workout_form.dart';

/// The selected analysis source (requests go only there, nothing falls back).
({AiProvider provider, String model, String label}) selectedAi(BuildContext context) {
  final s = context.read<AppState>().settings;
  final kind = s.aiProvider;
  return (
    provider: context.read<AiHub>().of(kind),
    model: kind == AiProviderKind.chatgpt ? s.aiModel : s.claudeModel,
    label: kind.label,
  );
}

/// Photos → AI images, with the same limits as food analysis.
List<AiImage> toAiImages(List<PickedFile> files) => [
  for (final f in files)
    () {
      final mime = AiImage.mimeForName(f.name);
      if (mime == null) throw AiException('只支援 JPG、PNG、WebP 或 GIF 圖片');
      if (f.bytes.length > AiImage.maxBytes) throw AiException('圖片超過 12 MB，請先縮小');
      return AiImage(f.bytes, mime);
    }(),
];

String? imagesSha256(List<AiImage> images) {
  if (images.isEmpty) return null;
  final each = [for (final i in images) sha256.convert(i.bytes).toString()];
  return each.length == 1 ? each.single : sha256.convert(utf8.encode(each.join(','))).toString();
}

/// Up to [WorkoutAi.maxPhotos] photos with camera / gallery buttons.
class PhotoPickerRow extends StatelessWidget {
  const PhotoPickerRow({super.key, required this.photos, required this.onChanged, this.enabled = true});
  final List<PickedFile> photos;
  final VoidCallback onChanged;
  final bool enabled;

  Future<void> _add(BuildContext context, {required bool camera}) async {
    final room = WorkoutAi.maxPhotos - photos.length;
    if (room < 1) return;
    try {
      final io = context.read<FileIo>();
      final files = camera ? [?await io.pickPhoto(camera: true)] : await io.pickPhotos(limit: room);
      photos.addAll(files.take(room));
      onChanged();
    } catch (e) {
      if (context.mounted) showMessage(context, '無法取得照片：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final full = photos.length >= WorkoutAi.maxPhotos;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (context.read<FileIo>().canTakePhoto)
          OutlinedButton.icon(
            onPressed: !enabled || full ? null : () => _add(context, camera: true),
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('拍照'),
          ),
        OutlinedButton.icon(
          onPressed: !enabled || full ? null : () => _add(context, camera: false),
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('選照片'),
        ),
        for (var i = 0; i < photos.length; i++)
          InputChip(
            avatar: const Icon(Icons.photo_outlined, size: 18),
            label: Text('照片 ${i + 1}'),
            onDeleted: enabled
                ? () {
                    photos.removeAt(i);
                    onChanged();
                  }
                : null,
          ),
      ],
    );
  }
}

/// Saved training menus.
class PlanListPage extends StatelessWidget {
  const PlanListPage({super.key});

  @override
  Widget build(BuildContext context) {
    final plans = context.watch<AppState>().plans;
    return Scaffold(
      appBar: AppBar(title: const Text('訓練菜單')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openNewPlan(context),
        icon: const Icon(Icons.add),
        label: const Text('新增菜單'),
      ),
      body: plans.isEmpty
          ? const EmptyHint(icon: Icons.fitness_center, text: '還沒有菜單。可以自己排，或讓 AI 依你的器材排一份。')
          : ListView(
              padding: const EdgeInsets.only(bottom: 88),
              children: [
                for (final p in plans)
                  ListTile(
                    leading: Icon(p.source == 'ai' ? Icons.auto_awesome : Icons.fitness_center),
                    title: Text(p.name),
                    subtitle: Text(
                      p.items.map((i) => i.name).join('、'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => PlanDetailPage(planId: p.id)),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Asks how to start a plan: by hand or with AI.
Future<void> openNewPlan(BuildContext context) async {
  final ai = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.auto_awesome),
            title: const Text('AI 依我的器材排菜單'),
            subtitle: const Text('寫下或拍下你有的器材，AI 排好後可再修改'),
            onTap: () => Navigator.pop(ctx, true),
          ),
          ListTile(
            leading: const Icon(Icons.edit_note),
            title: const Text('自己建立'),
            onTap: () => Navigator.pop(ctx, false),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (ai == null || !context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ai ? const AiPlanPage() : const PlanEditPage(),
    ),
  );
}

class PlanDetailPage extends StatelessWidget {
  const PlanDetailPage({super.key, required this.planId});
  final String planId;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final plan = state.plans.where((p) => p.id == planId).firstOrNull;
    if (plan == null) return Scaffold(appBar: AppBar());
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(
        title: Text(plan.name),
        actions: [
          IconButton(
            tooltip: '編輯菜單',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => PlanEditPage(plan: plan)),
            ),
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: '刪除菜單',
            onPressed: () async {
              final ok = await confirm(
                context,
                title: '刪除菜單？',
                message: '「${plan.name}」會被刪除，已記錄的運動不受影響。',
                action: '刪除',
                destructive: true,
              );
              if (!ok || !context.mounted) return;
              await context.read<AppState>().deletePlan(plan.id);
              if (context.mounted) Navigator.pop(context);
            },
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          for (var i = 0; i < plan.items.length; i++)
            Card(
              child: ListTile(
                leading: CircleAvatar(child: Text('${i + 1}')),
                title: Text(plan.items[i].name),
                subtitle: Text(
                  [
                    plan.items[i].kind.label,
                    if (plan.items[i].detail.isNotEmpty) plan.items[i].detail,
                    if (plan.items[i].note.isNotEmpty) plan.items[i].note,
                  ].join(' · '),
                ),
              ),
            ),
          if (plan.notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(plan.notes, style: t.textTheme.bodySmall?.copyWith(color: muted)),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<bool>(
                builder: (_) => WorkoutEditPage(
                  title: '記錄：${plan.name}',
                  day: state.today,
                  source: 'plan',
                  drafts: [for (final i in plan.items) WorkoutDraft.fromPlan(i)],
                ),
              ),
            ),
            icon: const Icon(Icons.playlist_add_check),
            label: const Text('照這份菜單記錄今天'),
          ),
          const SizedBox(height: 4),
          Text(
            '會列出每個動作，勾選今天做完的、改成實際的組數重量再儲存。',
            style: t.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}

/// Creates or edits a plan. A new AI plan arrives here for review first.
class PlanEditPage extends StatefulWidget {
  const PlanEditPage({super.key, this.plan, this.isNew = false});

  /// Null = start an empty plan.
  final WorkoutPlan? plan;

  /// The plan is not stored yet (e.g. just made by AI).
  final bool isNew;

  @override
  State<PlanEditPage> createState() => _PlanEditPageState();
}

class _PlanEditPageState extends State<PlanEditPage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.plan?.name ?? '');
  late final _notes = TextEditingController(text: widget.plan?.notes ?? '');
  late final List<PlanItem> _items = [...?widget.plan?.items];

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _editItem([int? index]) async {
    final item = await showDialog<PlanItem>(
      context: context,
      builder: (_) => _PlanItemDialog(item: index == null ? null : _items[index]),
    );
    if (item == null) return;
    setState(() => index == null ? _items.add(item) : _items[index] = item);
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    if (_items.isEmpty) {
      showMessage(context, '請至少加入一個動作');
      return;
    }
    final state = context.read<AppState>();
    final old = widget.plan;
    final isNew = old == null || widget.isNew;
    final plan = old == null
        ? state.newPlan(name: _name.text.trim(), items: _items, notes: _notes.text.trim())
        : old.copyWith(name: _name.text.trim(), items: _items, notes: _notes.text.trim());
    await state.savePlan(plan, isNew: isNew);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.plan == null || widget.isNew ? '新菜單' : '編輯菜單'),
        actions: [TextButton(onPressed: _save, child: const Text('儲存'))],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: '菜單名稱', hintText: '例如：週一 上半身'),
              validator: (v) => Validation.name(v, label: '菜單名稱', max: 80),
            ),
            const SizedBox(height: 12),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (a, b) => setState(() => _items.insert(b, _items.removeAt(a))),
              children: [
                for (var i = 0; i < _items.length; i++)
                  Card(
                    key: ObjectKey(_items[i]),
                    child: ListTile(
                      leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                      title: Text(_items[i].name),
                      subtitle: Text(
                        [
                          _items[i].kind.label,
                          if (_items[i].detail.isNotEmpty) _items[i].detail,
                          if (_items[i].note.isNotEmpty) _items[i].note,
                        ].join(' · '),
                      ),
                      onTap: () => _editItem(i),
                      trailing: IconButton(
                        tooltip: '移除',
                        onPressed: () => setState(() => _items.removeAt(i)),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _items.length >= WorkoutPlan.maxItems ? null : () => _editItem(),
                icon: const Icon(Icons.add),
                label: const Text('加入動作'),
              ),
            ),
            TextFormField(
              controller: _notes,
              minLines: 1,
              maxLines: 6,
              maxLength: 2000,
              decoration: const InputDecoration(labelText: '說明（選填）'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check), label: const Text('儲存菜單')),
          ],
        ),
      ),
    );
  }
}

class _PlanItemDialog extends StatefulWidget {
  const _PlanItemDialog({this.item});
  final PlanItem? item;

  @override
  State<_PlanItemDialog> createState() => _PlanItemDialogState();
}

class _PlanItemDialogState extends State<_PlanItemDialog> {
  final _form = GlobalKey<FormState>();
  late final WorkoutDraft _d = widget.item == null
      ? WorkoutDraft(name: '')
      : WorkoutDraft.fromPlan(widget.item!);
  late final _note = TextEditingController(text: widget.item?.note ?? '');

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.item == null ? '加入動作' : '編輯動作'),
    contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
    content: SizedBox(
      width: 520,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              WorkoutDraftEditor(draft: _d, forPlan: true),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextFormField(
                  controller: _note,
                  maxLength: 300,
                  decoration: const InputDecoration(labelText: '動作重點（選填）'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
      FilledButton(
        onPressed: () {
          if (!(_form.currentState?.validate() ?? false)) return;
          _d.tidy();
          Navigator.pop(
            context,
            PlanItem(
              name: _d.name.trim(),
              kind: _d.kind,
              sets: _d.sets,
              reps: _d.reps,
              weightKg: _d.weightKg,
              durationMin: _d.durationMin,
              note: _note.text.trim(),
            ),
          );
        },
        child: const Text('確定'),
      ),
    ],
  );
}

/// Asks the selected AI source for a one-session plan from the user's
/// equipment (typed and / or photographed).
class AiPlanPage extends StatefulWidget {
  const AiPlanPage({super.key});

  static const goals = ['增肌', '減脂', '體能／耐力', '一般健康'];
  static const minutes = [20, 30, 45, 60, 90];
  static const levels = ['初學', '中等', '進階'];

  @override
  State<AiPlanPage> createState() => _AiPlanPageState();
}

class _AiPlanPageState extends State<AiPlanPage> {
  late final _equipment = TextEditingController(
    text: context.read<AppState>().settings.gymEquipment,
  );
  final _extra = TextEditingController();
  final List<PickedFile> _photos = [];
  String _goal = AiPlanPage.goals.first;
  int _minutes = 45;
  String _level = AiPlanPage.levels.first;
  bool _busy = false;

  @override
  void dispose() {
    _equipment.dispose();
    _extra.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    final equipment = _equipment.text.trim();
    if (equipment.isEmpty && _photos.isEmpty) {
      showMessage(context, '請寫下你有的器材，或拍幾張器材照片');
      return;
    }
    if (equipment.length > AppSettings.maxEquipment) {
      showMessage(context, '器材描述最多 ${AppSettings.maxEquipment} 字');
      return;
    }
    final state = context.read<AppState>();
    final ai = selectedAi(context);
    setState(() => _busy = true);
    try {
      final images = toAiImages(_photos);
      final request = PlanRequest(
        equipment: equipment,
        goal: _goal,
        minutes: _minutes,
        level: _level,
        extra: _extra.text,
      );
      final r = await WorkoutAi.makePlan(
        ai.provider,
        model: ai.model,
        request: request,
        images: images,
        create: (name, items, notes) =>
            state.newPlan(name: name, items: items, notes: notes, source: 'ai'),
      );
      final record = await state.recordAnalysis(
        kind: AiKind.workoutPlan,
        provider: ai.provider.id,
        model: ai.provider.lastModelUsed ?? (ai.model.isEmpty ? 'default' : ai.model),
        inputText: WorkoutAi.planRequest(request, photos: images.length).split('\n').skip(1).join('\n'),
        imageSha256: imagesSha256(images),
        resultJson: jsonEncode({
          'name': r.plan.name,
          'items': [for (final i in r.plan.items) i.toJson()],
          'notes': r.plan.notes,
        }),
      );
      if (equipment != state.settings.gymEquipment) {
        await state.saveSettings(state.settings.copyWith(gymEquipment: equipment));
      }
      if (!mounted) return;
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => PlanEditPage(plan: r.plan, isNew: true)),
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

  Widget _choices<T>(String label, List<T> values, T selected, void Function(T) set, String Function(T) text) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final v in values)
                  ChoiceChip(
                    label: Text(text(v)),
                    selected: v == selected,
                    onSelected: _busy ? null : (_) => setState(() => set(v)),
                  ),
              ],
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final ai = selectedAi(context);
    return Scaffold(
      appBar: AppBar(title: const Text('AI 排菜單')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          FoxSays(
            mood: FoxMood.happy,
            text: PersonaAvatar.of(context).fill('跟{self}說你有哪些器材，或直接拍給我看，我幫你排一份。'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _equipment,
            enabled: !_busy,
            minLines: 2,
            maxLines: 5,
            maxLength: AppSettings.maxEquipment,
            decoration: const InputDecoration(
              labelText: '我有的器材',
              hintText: '例如：跑步機、啞鈴 5–20 kg、史密斯機、滑輪機、瑜珈墊',
            ),
          ),
          PhotoPickerRow(photos: _photos, enabled: !_busy, onChanged: () => setState(() {})),
          _choices('目標', AiPlanPage.goals, _goal, (v) => _goal = v, (v) => v),
          _choices('時間', AiPlanPage.minutes, _minutes, (v) => _minutes = v, (v) => '$v 分鐘'),
          _choices('程度', AiPlanPage.levels, _level, (v) => _level = v, (v) => v),
          const SizedBox(height: 12),
          TextField(
            controller: _extra,
            enabled: !_busy,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: '補充（選填）',
              hintText: '例如：今天練腿、膝蓋不太舒服、想加核心',
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _make,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome),
            label: Text(_busy ? '排菜單中…' : '請 AI 排菜單'),
          ),
          const SizedBox(height: 8),
          Text(
            '使用「${ai.label}」。器材描述會記住，下次不用重打；照片只用來辨認器材，不會儲存。'
            '菜單僅供參考，有傷病請先諮詢醫師或物理治療師。',
            style: t.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}
