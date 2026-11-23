import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/ai_persona.dart';
import '../../core/services/file_io.dart';
import '../../widgets/common.dart';
import '../../widgets/fox_mascot.dart';
import '../dashboard/fox_lines.dart';

/// Shrinks a picked picture to a small square-ish PNG for the avatar.
Future<Uint8List> shrinkAvatar(Uint8List bytes, {int side = 160}) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: side);
  final frame = await codec.getNextFrame();
  final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
  frame.image.dispose();
  if (data == null) throw StateError('無法轉換圖片');
  return data.buffer.asUint8List();
}

/// 「AI 人設」: name, how to address the user, personality, teasing, reply
/// length, avatar and diet. Two rules are fixed and shown as such.
class PersonaPage extends StatefulWidget {
  const PersonaPage({super.key});

  @override
  State<PersonaPage> createState() => _PersonaPageState();
}

class _PersonaPageState extends State<PersonaPage> {
  late AiPersona _p = context.read<AppState>().settings.persona;
  late final _name = TextEditingController(text: _p.name);
  late final _user = TextEditingController(text: _p.userCall);
  late final _self = TextEditingController(text: _p.selfCall);
  late final _desc = TextEditingController(text: _p.customDescription);
  late final _diet = TextEditingController(text: _p.dietNotes);
  final _form = GlobalKey<FormState>();
  bool _dirty = false;

  @override
  void dispose() {
    for (final c in [_name, _user, _self, _desc, _diet]) {
      c.dispose();
    }
    super.dispose();
  }

  void _set(AiPersona next) => setState(() {
    _p = next;
    _dirty = true;
  });

  AiPersona get _current => _p.copyWith(
    name: _name.text.trim(),
    userCall: _user.text.trim(),
    selfCall: _self.text.trim(),
    customDescription: _desc.text.trim(),
    dietNotes: _diet.text.trim(),
  );

  Future<void> _pickAvatar() async {
    try {
      final files = await context.read<FileIo>().pickPhotos(limit: 1);
      if (files.isEmpty || !mounted) return;
      final small = await shrinkAvatar(files.first.bytes);
      if (small.length > AiPersona.maxAvatarBytes) {
        if (mounted) showMessage(context, '圖片太大，請換一張');
        return;
      }
      _set(_p.copyWith(avatar: AvatarKind.image, avatarImage: () => small));
    } catch (e) {
      if (mounted) showMessage(context, '無法使用這張圖片：$e');
    }
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final state = context.read<AppState>();
    await state.saveSettings(state.settings.copyWith(persona: _current));
    if (!mounted) return;
    setState(() => _dirty = false);
    showMessage(context, '已儲存 AI 人設');
  }

  Future<void> _reset() async {
    final ok = await confirm(
      context,
      title: '恢復成小狐狸？',
      message: '名字、稱呼、個性、頭像都會回到預設；飲食偏好會保留。',
      action: '恢復預設',
    );
    if (!ok) return;
    final keepDiet = _current;
    setState(() {
      _p = AiPersona.defaults.copyWith(diet: keepDiet.diet, dietNotes: keepDiet.dietNotes);
      _name.text = _p.name;
      _user.text = _p.userCall;
      _self.text = _p.selfCall;
      _desc.text = '';
      _dirty = true;
    });
  }

  static String? _short(String? v) {
    final s = v?.trim() ?? '';
    if (s.isEmpty) return '不能空白';
    if (s.length > AiPersona.maxName) return '最多 ${AiPersona.maxName} 個字';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final preview = _current;
    final sample = foxLine(persona: preview, hour: 15, entriesToday: 0, calories: 0, calorieGoal: 2000);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirm(
          context,
          title: '還沒儲存',
          message: '要放棄這次的修改嗎？',
          action: '放棄修改',
          destructive: true,
        );
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('AI 人設'),
          actions: [
            TextButton(onPressed: _reset, child: const Text('恢復預設')),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(onPressed: _dirty ? _save : null, child: const Text('儲存')),
            ),
          ],
        ),
        body: Form(
          key: _form,
          onChanged: () => setState(() => _dirty = true),
          child: PageBody(
            maxWidth: 720,
            children: [
              // Preview with the avatar being edited (not yet saved).
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _AvatarPreview(persona: preview, size: 72),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('首頁會這樣說', style: t.textTheme.bodySmall?.copyWith(color: muted)),
                            const SizedBox(height: 4),
                            Text(sample.text),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              gap,
              SectionCard(
                title: '名字與稱呼',
                child: Column(
                  children: [
                    TextFormField(
                      controller: _name,
                      decoration: const InputDecoration(labelText: '角色名字', helperText: '例如：小狐狸、小貓、阿營'),
                      validator: _short,
                    ),
                    gap,
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _user,
                            decoration: const InputDecoration(labelText: '怎麼叫你', helperText: '例如：老大、主人、你'),
                            validator: _short,
                          ),
                        ),
                        gap,
                        Expanded(
                          child: TextFormField(
                            controller: _self,
                            decoration: const InputDecoration(labelText: '角色自稱', helperText: '例如：本神使、我'),
                            validator: _short,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              gap,
              SectionCard(
                title: '個性與語氣',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RadioGroup<PersonaStyle>(
                      groupValue: _p.style,
                      onChanged: (v) => _set(_p.copyWith(style: v)),
                      child: Column(
                        children: [
                          for (final s in PersonaStyle.values)
                            RadioListTile<PersonaStyle>(
                              contentPadding: EdgeInsets.zero,
                              value: s,
                              title: Text(s.label),
                              subtitle: Text(s.hint),
                            ),
                        ],
                      ),
                    ),
                    if (_p.style == PersonaStyle.custom)
                      TextFormField(
                        controller: _desc,
                        maxLines: 4,
                        maxLength: AiPersona.maxDescription,
                        decoration: const InputDecoration(
                          labelText: '個性描述',
                          hintText: '例如：像學姊一樣照顧人，講話溫柔但很直接，喜歡用比喻。',
                        ),
                        validator: (v) =>
                            (v?.trim().isEmpty ?? true) ? '選「自訂」時請寫一段個性描述' : null,
                      ),
                    gap,
                    Text('吐槽程度', style: t.textTheme.titleSmall),
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('不吐槽')),
                        ButtonSegment(value: 1, label: Text('偶爾')),
                        ButtonSegment(value: 2, label: Text('愛吐槽')),
                      ],
                      selected: {_p.teasing},
                      onSelectionChanged: (v) => _set(_p.copyWith(teasing: v.first)),
                    ),
                    gap,
                    Text('回答長度', style: t.textTheme.titleSmall),
                    SegmentedButton<ReplyLength>(
                      segments: [
                        for (final l in ReplyLength.values) ButtonSegment(value: l, label: Text(l.label)),
                      ],
                      selected: {_p.length},
                      onSelectionChanged: (v) => _set(_p.copyWith(length: v.first)),
                    ),
                  ],
                ),
              ),
              gap,
              SectionCard(
                title: '頭像',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SegmentedButton<AvatarKind>(
                      segments: [
                        for (final a in AvatarKind.values) ButtonSegment(value: a, label: Text(a.label)),
                      ],
                      selected: {_p.avatar},
                      onSelectionChanged: (v) {
                        if (v.first == AvatarKind.image && _p.avatarImage == null) {
                          _pickAvatar();
                        } else {
                          _set(_p.copyWith(avatar: v.first));
                        }
                      },
                    ),
                    if (_p.avatar == AvatarKind.image) ...[
                      gap,
                      OutlinedButton.icon(
                        onPressed: _pickAvatar,
                        icon: const Icon(Icons.image_outlined),
                        label: const Text('換一張圖片'),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      '圖片會縮成小圖存在這台裝置（並跟著備份）；App 圖示仍是小狐狸。',
                      style: t.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              gap,
              SectionCard(
                title: '飲食偏好與限制',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final d in DietTag.values)
                          FilterChip(
                            label: Text(d.label),
                            selected: _p.diet.contains(d),
                            onSelected: (on) => _set(_p.copyWith(
                              diet: on ? {..._p.diet, d} : ({..._p.diet}..remove(d)),
                            )),
                          ),
                      ],
                    ),
                    gap,
                    TextFormField(
                      controller: _diet,
                      maxLength: AiPersona.maxDietNotes,
                      decoration: const InputDecoration(
                        labelText: '其他（選填）',
                        hintText: '例如：花生過敏、不吃香菜、乳糖不耐',
                      ),
                    ),
                    Text(
                      '聊天推薦時會避開不符合的食物。過敏請仍自行確認成分，AI 估計不能保證正確。',
                      style: t.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              gap,
              SectionCard(
                title: '固定規則（不能修改）',
                child: Text(
                  '不論怎麼設定，${preview.name}都不會評論你的身材、外表或體重數字，也不做醫療診斷。'
                  '這兩條會放在 AI 指示的最後，優先於自訂個性。',
                  style: t.textTheme.bodyMedium?.copyWith(color: muted),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

/// Avatar for an unsaved persona (the app-wide one reads saved settings).
class _AvatarPreview extends StatelessWidget {
  const _AvatarPreview({required this.persona, required this.size});
  final AiPersona persona;
  final double size;

  @override
  Widget build(BuildContext context) {
    final image = persona.avatarImage;
    return switch (persona.avatar) {
      AvatarKind.none => const SizedBox.shrink(),
      AvatarKind.image when image != null => ClipOval(
        child: Image.memory(image, width: size, height: size, fit: BoxFit.cover),
      ),
      _ => FoxMascot(size: size),
    };
  }
}
