import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/records.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/file_io.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import '../../widgets/fox_mascot.dart';
import 'ai_provider.dart';
import 'chat_text.dart';

class _Msg {
  _Msg({
    required this.fromUser,
    required this.text,
    this.photos = const [],
    int photoCount = 0,
    this.error = false,
  }) : photoCount = photos.isNotEmpty ? photos.length : photoCount;

  factory _Msg.saved(ChatMessage m) =>
      _Msg(fromUser: m.fromUser, text: m.text, photoCount: m.photoCount);

  final bool fromUser;
  final String text;

  /// Photos of a question asked in this session (kept for a retry only).
  final List<PickedFile> photos;
  final int photoCount;
  final bool error;
}

const _photoOnly = '（請看照片）';

String _dayTitle(String key) {
  final d = LogDay.parse(key);
  return '${d.year}/${d.label}';
}

String _kb(int bytes) =>
    bytes < 1024 ? '$bytes B' : '${(bytes / 1024).toStringAsFixed(1)} KB';

/// 「問小狐狸」: quick questions about food while ordering (鹹水雞, 滷味…).
/// Uses the selected subscription source. Each answered question is saved
/// under today's log day (text only); reopening continues today's chat and
/// earlier days are in the history. Pops with a food description when the
/// user wants to turn an answer into a record (it then goes through the
/// normal analysis and confirmation).
class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.provider,
    required this.model,
    required this.sourceLabel,
  });

  final AiProvider provider;
  final String model;
  final String sourceLabel;

  static const maxPhotos = 2;
  static const suggestions = [
    '鹹水雞想點雞腿、花椰菜、玉米筍，大概多少熱量？',
    '滷味怎麼挑比較低卡、蛋白質又夠？',
    '我今天還能吃什麼？',
  ];

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<_Msg> _msgs = [];
  final List<PickedFile> _photos = [];
  bool _busy = false;
  bool _loading = true;
  String? _streaming;
  late String _day;

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    _day = state.today.key;
    state.chatOn(_day).then((saved) {
      if (!mounted) return;
      setState(() {
        _msgs.insertAll(0, saved.map(_Msg.saved));
        _loading = false;
      });
      _toBottom();
    }, onError: (_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _todayContext(AppState s) {
    final sum = s.summaryOn(s.today);
    String part(String name, double actual, double goal, String unit) {
      final left = goal - actual;
      return '$name 已吃 ${fmt(actual, digits: 0)}$unit／目標 ${fmt(goal, digits: 0)}$unit'
          '（${left >= 0 ? '還剩 ${fmt(left, digits: 0)}' : '超過 ${fmt(-left, digits: 0)}'}$unit）';
    }

    final g = s.settings.goals;
    final moves = s.workoutsOn(s.today);
    final burned = s.burnedOn(s.today);
    return [
      part('熱量', sum.total.calories, g.calories, ' kcal'),
      part('蛋白質', sum.total.protein, g.protein, ' g'),
      part('脂肪', sum.total.fat, g.fat, ' g'),
      part('碳水', sum.total.carbs, g.carbs, ' g'),
      if (moves.isNotEmpty)
        '今天運動：${moves.map((w) => w.name).take(6).join('、')}'
            '${burned > 0 ? '，約消耗 ${fmt(burned, digits: 0)} kcal（不含在目標內）' : ''}',
    ].join('；');
  }

  void _toBottom({bool animate = true}) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_scroll.hasClients) return;
    if (!animate) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    } else {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  });

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (_busy || _loading || (text.isEmpty && _photos.isEmpty)) return;
    final photos = List<PickedFile>.of(_photos);
    final images = <AiImage>[];
    for (final p in photos) {
      final mime = AiImage.mimeForName(p.name);
      if (mime == null || p.bytes.length > AiImage.maxBytes) {
        showMessage(context, '只支援 12 MB 以內的 JPG、PNG、WebP 或 GIF 圖片');
        return;
      }
      images.add(AiImage(p.bytes, mime));
    }
    final state = context.read<AppState>();
    // A question asked after the day changed goes to the new day.
    final day = state.today.key;
    if (day != _day) {
      _day = day;
      _msgs.removeWhere((m) => !m.error);
    }
    final question = text.isEmpty ? _photoOnly : text;
    setState(() {
      _msgs.add(_Msg(fromUser: true, text: question, photos: photos));
      _photos.clear();
      _input.clear();
      _busy = true;
      _streaming = '';
    });
    _toBottom();
    // Keep the request small: the most recent exchanges of today are enough.
    final history = _msgs.where((m) => !m.error).toList();
    final recent = history.length > 20 ? history.sublist(history.length - 20) : history;
    final prompt = AiPrompts.chatPrompt(
      persona: state.settings.persona,
      today: _todayContext(state),
      turns: [
        for (final m in recent)
          ChatTurn(fromUser: m.fromUser, text: m.text, photoCount: m.photoCount),
      ],
    );
    try {
      final reply = (await widget.provider.chat(
        model: widget.model,
        prompt: prompt,
        images: images,
        onText: (soFar) {
          if (!mounted) return;
          // Follow the reply as it grows, unless the user scrolled up to read.
          final follow = !_scroll.hasClients ||
              _scroll.position.maxScrollExtent - _scroll.position.pixels < 80;
          setState(() => _streaming = soFar);
          if (follow) _toBottom(animate: false);
        },
      )).trim();
      await state.saveChatExchange(
        day: day,
        question: question,
        photoCount: photos.length,
        answer: reply,
        provider: widget.provider.id,
      );
      if (!mounted) return;
      setState(() => _msgs.add(_Msg(fromUser: false, text: reply)));
    } on AiException catch (e) {
      if (mounted) setState(() => _msgs.add(_Msg(fromUser: false, text: e.message, error: true)));
    } catch (e) {
      if (mounted) setState(() => _msgs.add(_Msg(fromUser: false, text: '發生錯誤：$e', error: true)));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _streaming = null;
        });
        _toBottom();
      }
    }
  }

  Future<void> _addPhoto({required bool camera}) async {
    final room = ChatPage.maxPhotos - _photos.length;
    if (room < 1) return;
    try {
      final io = context.read<FileIo>();
      final files = camera ? [?await io.pickPhoto(camera: true)] : await io.pickPhotos(limit: room);
      if (files.isNotEmpty && mounted) setState(() => _photos.addAll(files.take(room)));
    } catch (e) {
      if (mounted) showMessage(context, '無法取得照片：$e');
    }
  }

  Future<void> _deleteToday() async {
    final ok = await confirm(
      context,
      title: '刪除今天的對話？',
      message: '${_dayTitle(_day)} 的聊天紀錄會從這台裝置刪除，無法復原。飲食紀錄不受影響。',
      action: '刪除',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await context.read<AppState>().deleteChatDay(_day);
    if (mounted) setState(_msgs.clear);
  }

  /// Resends the last question after a failure (it was never saved).
  void _retry() {
    final lastUser = _msgs.lastIndexWhere((m) => m.fromUser);
    if (lastUser < 0) return;
    final q = _msgs[lastUser];
    setState(() {
      _msgs.removeRange(lastUser, _msgs.length);
      _photos
        ..clear()
        ..addAll(q.photos);
    });
    _send(q.text == _photoOnly ? '' : q.text);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final canCamera = context.read<FileIo>().canTakePhoto;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const FoxLogo(size: 28),
            const SizedBox(width: 10),
            Text('問${PersonaAvatar.of(context).name}'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '聊天紀錄',
            onPressed: _busy
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const ChatHistoryPage()),
                  ),
            icon: const Icon(Icons.history),
          ),
          IconButton(
            tooltip: '刪除今天的對話',
            onPressed: _busy || _msgs.isEmpty ? null : _deleteToday,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                children: [
                  if (!_loading && _msgs.isEmpty) ...[
                    FoxSays(
                      mood: FoxMood.happy,
                      text: PersonaAvatar.of(context).fill(
                        '要買什麼？鹹水雞、滷味、便當都可以問{self}，也可以拍菜單或攤位給我看。',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final q in ChatPage.suggestions)
                          ActionChip(label: Text(q), onPressed: _busy ? null : () => _send(q)),
                      ],
                    ),
                  ],
                  for (final m in _msgs)
                    ChatBubble(
                      fromUser: m.fromUser,
                      text: m.text,
                      photoCount: m.photoCount,
                      error: m.error,
                      actions: m.fromUser
                          ? const []
                          : [
                              if (!m.error)
                                TextButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () {
                                          final plain = ChatText.plain(m.text);
                                          Navigator.pop(
                                            context,
                                            plain.length > 500 ? plain.substring(0, 500) : plain,
                                          );
                                        },
                                  icon: const Icon(Icons.playlist_add, size: 18),
                                  label: const Text('拿去分析記錄'),
                                ),
                              if (m.error)
                                TextButton.icon(
                                  onPressed: _busy ? null : _retry,
                                  icon: const Icon(Icons.refresh, size: 18),
                                  label: const Text('重試'),
                                ),
                            ],
                    ),
                  if (_streaming != null)
                    ChatBubble(
                      fromUser: false,
                      text: _streaming!.isEmpty ? '想一下喔…' : _streaming!,
                    ),
                ],
              ),
            ),
            if (_photos.isNotEmpty)
              SizedBox(
                height: 64,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (var i = 0; i < _photos.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InputChip(
                          avatar: const Icon(Icons.photo_outlined, size: 18),
                          label: Text('照片 ${i + 1}'),
                          onDeleted: () => setState(() => _photos.removeAt(i)),
                        ),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (canCamera)
                    IconButton(
                      tooltip: '拍照',
                      onPressed: _busy || _photos.length >= ChatPage.maxPhotos
                          ? null
                          : () => _addPhoto(camera: true),
                      icon: const Icon(Icons.photo_camera_outlined),
                    ),
                  IconButton(
                    tooltip: '選照片',
                    onPressed: _busy || _photos.length >= ChatPage.maxPhotos
                        ? null
                        : () => _addPhoto(camera: false),
                    icon: const Icon(Icons.photo_library_outlined),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 500,
                      maxLengthEnforcement: MaxLengthEnforcement.enforced,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: '例如：滷味點豆干、海帶、貢丸，熱量多少？',
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filled(
                    tooltip: '送出',
                    onPressed: _busy || _loading ? null : () => _send(),
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '使用「${widget.sourceLabel}」回答；你今天吃了多少與目標會一起送出。'
                '對話依日期存在這台裝置，只存文字、不存照片。數字是估計值。',
                style: t.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One chat message; 小狐狸's messages have the mascot beside them.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.fromUser,
    required this.text,
    this.photoCount = 0,
    this.error = false,
    this.actions = const [],
  });

  final bool fromUser;
  final String text;
  final int photoCount;
  final bool error;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final dark = t.brightness == Brightness.dark;
    final color = fromUser
        ? t.colorScheme.primaryContainer
        : error
        ? t.colorScheme.errorContainer
        : (dark ? const Color(0xFF47293A) : const Color(0xFFFFE6EE));
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 520),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (photoCount > 0) Text('（附 $photoCount 張照片）', style: t.textTheme.bodySmall),
          SelectableText.rich(ChatText.spans(text, t.textTheme.bodyMedium?.copyWith(height: 1.45))),
        ],
      ),
    );
    if (fromUser) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Align(alignment: Alignment.centerRight, child: bubble),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PersonaAvatar(size: 40, mood: error ? FoxMood.gentle : FoxMood.smug),
          const SizedBox(width: 6),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [bubble, ...actions],
            ),
          ),
        ],
      ),
    );
  }
}

/// Saved chats, one row per day, newest first.
class ChatHistoryPage extends StatefulWidget {
  const ChatHistoryPage({super.key});

  @override
  State<ChatHistoryPage> createState() => _ChatHistoryPageState();
}

class _ChatHistoryPageState extends State<ChatHistoryPage> {
  List<({String day, int count, int bytes})>? _days;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await context.read<AppState>().chatDays();
    if (mounted) setState(() => _days = d);
  }

  Future<void> _delete({String? day}) async {
    final ok = await confirm(
      context,
      title: day == null ? '刪除全部聊天紀錄？' : '刪除這天的對話？',
      message: '${day == null ? '所有日期' : _dayTitle(day)}的聊天紀錄會從這台裝置刪除，無法復原。飲食紀錄不受影響。',
      action: '刪除',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final state = context.read<AppState>();
    if (day == null) {
      await state.deleteAllChats();
    } else {
      await state.deleteChatDay(day);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final days = _days;
    final t = Theme.of(context);
    final total = days?.fold<int>(0, (s, d) => s + d.bytes) ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('聊天紀錄'),
        actions: [
          IconButton(
            tooltip: '刪除全部',
            onPressed: days == null || days.isEmpty ? null : () => _delete(),
            icon: const Icon(Icons.delete_forever_outlined),
          ),
        ],
      ),
      body: days == null
          ? const Center(child: CircularProgressIndicator())
          : days.isEmpty
          ? const EmptyHint(icon: Icons.chat_bubble_outline, text: '還沒有聊天紀錄')
          : ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    '共 ${days.length} 天，文字約 ${_kb(total)}',
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                ),
                for (final d in days)
                  ListTile(
                    leading: const Icon(Icons.chat_bubble_outline),
                    title: Text(_dayTitle(d.day)),
                    subtitle: Text('${d.count ~/ 2} 個問題 · ${_kb(d.bytes)}'),
                    trailing: IconButton(
                      tooltip: '刪除這天',
                      onPressed: () => _delete(day: d.day),
                      icon: const Icon(Icons.delete_outline),
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => _ChatDayPage(day: d.day)),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _ChatDayPage extends StatefulWidget {
  const _ChatDayPage({required this.day});
  final String day;

  @override
  State<_ChatDayPage> createState() => _ChatDayPageState();
}

class _ChatDayPageState extends State<_ChatDayPage> {
  // Loaded once; a rebuild (keyboard, rotation, theme) must not re-query.
  late final Future<List<ChatMessage>> _msgs = context.read<AppState>().chatOn(widget.day);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_dayTitle(widget.day))),
    body: FutureBuilder<List<ChatMessage>>(
      future: _msgs,
      builder: (context, snap) {
        final msgs = snap.data;
        if (msgs == null) return const Center(child: CircularProgressIndicator());
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final m in msgs)
              ChatBubble(fromUser: m.fromUser, text: m.text, photoCount: m.photoCount),
          ],
        );
      },
    ),
  );
}
