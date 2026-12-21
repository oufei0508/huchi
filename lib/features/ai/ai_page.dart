import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../app/view_state.dart';
import '../../core/models/app_settings.dart';
import '../../core/models/records.dart';
import '../../core/services/file_io.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import '../../widgets/fox_mascot.dart';
import '../auth/chatgpt_auth.dart';
import '../auth/oauth_support.dart';
import '../body_metrics/body_page.dart';
import 'ai_provider.dart';
import 'chat_page.dart';
import 'claude/claude_provider.dart';
import 'provider_cards.dart';

/// AI page: choice of analysis source (GPT plan / Claude plan), each with its
/// own sign-in and model, then food analysis (photo / text), body-report
/// reading and trend summary. Both sources return the same result format and
/// every result is a draft the user must review and confirm before anything
/// is written.
class AiPage extends StatefulWidget {
  const AiPage({super.key});

  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  final _desc = TextEditingController();
  final List<PickedFile> _photos = [];
  List<AiModel>? _models;
  bool _busy = false;
  String? _busyLabel;
  String? _summary;

  /// Current unconfirmed food draft.
  List<FoodEstimate>? _draft;
  String _draftNotes = '';
  AiAnalysis? _draftRecord;
  MealType? _draftMeal;

  @override
  void initState() {
    super.initState();
    // Android can stop the app while the camera is open; get that photo back.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final lost = await context.read<FileIo>().recoverLostPhoto();
        if (lost == null || !mounted) return;
        setState(() => _addPhotos([lost]));
        showMessage(context, '已取回剛才拍的照片，可直接分析');
      } catch (_) {
        // Nothing to recover; not worth bothering the user.
      }
    });
  }

  @override
  void dispose() {
    _desc.dispose();
    super.dispose();
  }

  int get _photoRoom => AiPrompts.maxFoodPhotos - _photos.length;

  void _addPhotos(List<PickedFile> files) =>
      _photos.addAll(files.take(_photoRoom.clamp(0, files.length)));

  /// Camera adds one photo; the gallery / file picker adds several at once.
  Future<void> _pickFoodPhoto({bool camera = false}) async {
    try {
      final io = context.read<FileIo>();
      final files = camera
          ? [?await io.pickPhoto(camera: true)]
          : await io.pickPhotos(limit: _photoRoom);
      if (files.isNotEmpty && mounted) setState(() => _addPhotos(files));
    } catch (e) {
      if (mounted) {
        showMessage(context, camera ? '無法開啟相機：$e' : '無法讀取照片：$e');
      }
    }
  }

  /// Android hands back temporary names such as `scaled_<uuid>.jpg`; those
  /// say nothing and push the size out of view, so show "照片" instead.
  static String _photoName(String name) =>
      name.startsWith('scaled_') || name.length > 28 ? '照片' : name;

  static String _sizeLabel(int bytes) => bytes < 1024 * 1024
      ? '${(bytes / 1024).round()} KB'
      : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

  AppSettings get _settings => context.read<AppState>().settings;

  /// The selected source. Requests go only here; nothing falls back.
  AiProviderKind get _kind => _settings.aiProvider;
  AiProvider get _provider => context.read<AiHub>().of(_kind);
  String get _model => _kind == AiProviderKind.chatgpt
      ? _settings.aiModel
      : _settings.claudeModel;

  /// Model stored with the analysis: what the provider says it used, else
  /// the selection.
  String _recordedModel(AiProvider provider) =>
      provider.lastModelUsed ?? (_model.isEmpty ? 'default' : _model);

  Future<void> _run(String label, Future<void> Function() task) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyLabel = label;
    });
    try {
      await task();
    } on SignInCancelled catch (e) {
      if (mounted) showMessage(context, e.message);
    } on OAuthException catch (e) {
      if (mounted) showMessage(context, e.message);
    } on AiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (e) {
      if (mounted) showMessage(context, '發生錯誤：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Runs an analysis on the selected source and names that source in any
  /// error, so it is clear which one failed and that no other was tried.
  Future<void> _runAi(String label, Future<void> Function() task) {
    final source = _kind.label;
    return _run('$label（$source）', () async {
      try {
        await task();
      } on AiException catch (e) {
        throw AiException('$source：${e.message}');
      }
    });
  }

  Future<void> _openChat(AiProviderKind kind) async {
    final text = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => ChatPage(provider: _provider, model: _model, sourceLabel: kind.label),
      ),
    );
    if (text == null || !mounted) return;
    setState(() => _desc.text = text);
    showMessage(context, '已帶入下方「食物分析」，確認描述後按「開始分析」');
  }

  /// One fingerprint for the whole set (a single photo keeps its own hash).
  static String? _imagesSha256(List<AiImage> images) {
    if (images.isEmpty) return null;
    final each = [for (final i in images) sha256.convert(i.bytes).toString()];
    return each.length == 1 ? each.single : sha256.convert(utf8.encode(each.join(','))).toString();
  }

  AiImage? _image(PickedFile? f) {
    if (f == null) return null;
    final mime = AiImage.mimeForName(f.name);
    if (mime == null) throw AiException('只支援 JPG、PNG、WebP 或 GIF 圖片');
    if (f.bytes.length > AiImage.maxBytes) throw AiException('圖片超過 12 MB，請先縮小');
    return AiImage(f.bytes, mime);
  }

  /// Signs in ([account] = reauthorize a saved registration, null = register
  /// a new account), then reloads the model list: a different account can
  /// have different models.
  Future<void> _signIn([ChatGptRegistration? account]) async {
    final auth = context.read<ChatGptAuth>();
    await _run('等待瀏覽器完成登入…', () async {
      await auth.signIn(account: account);
      if (mounted) setState(() => _models = null);
    });
    if (mounted && auth.isSignedIn) await _loadModels();
  }

  Future<void> _forget(ChatGptRegistration account) async {
    final ok = await confirm(
      context,
      title: '移除帳號',
      message:
          '從這台裝置移除「${account.label}」的登入註冊？\n'
          '這不會刪除任何飲食或體態資料。OpenAI 端的連線可在 ChatGPT 設定中解除。',
      action: '移除',
    );
    if (ok && mounted) await context.read<ChatGptAuth>().forget(account);
  }

  Future<void> _loadModels() => _run('讀取模型…', () async {
    final state = context.read<AppState>();
    final models = await context
        .read<AiHub>()
        .of(AiProviderKind.chatgpt)
        .listModels();
    if (!mounted) return;
    setState(() => _models = models);
    if (models.isEmpty) {
      showMessage(context, '此帳號目前沒有可用的模型');
    } else if (!models.any((m) => m.slug == state.settings.aiModel)) {
      await state.saveSettings(
        state.settings.copyWith(
          aiModel: models.first.slug,
          aiModelLabel: models.first.displayName,
        ),
      );
    }
  });

  Future<void> _analyzeFood() => _runAi('分析食物中…', () async {
    final state = context.read<AppState>();
    final provider = _provider;
    final model = _model;
    final images = [for (final p in _photos) _image(p)!];
    final result = await provider.analyzeFood(
      model: model,
      description: _desc.text,
      images: images,
    );
    final record = await state.recordAnalysis(
      kind: images.isEmpty ? AiKind.foodText : AiKind.foodPhoto,
      provider: provider.id,
      model: _recordedModel(provider),
      inputText: _desc.text.trim(),
      imageSha256: _imagesSha256(images),
      resultJson: jsonEncode({
        'items': [for (final i in result.items) i.toJson()],
        'notes': result.notes,
      }),
    );
    if (!mounted) return;
    setState(() {
      _draft = result.items;
      _draftNotes = result.notes;
      _draftRecord = record;
      _draftMeal = context.read<ViewState>().mealFilter;
    });
  });

  Future<void> _confirmDraft() async {
    final draft = _draft, record = _draftRecord;
    if (draft == null || record == null || draft.isEmpty) return;
    final state = context.read<AppState>();
    final view = context.read<ViewState>();
    final day = view.foodDay ?? state.today;
    final meal =
        _draftMeal ??
        MealType.forHour(state.clock.local(state.defaultInstant(day)).hour);
    final ok = await confirm(
      context,
      title: '寫入飲食紀錄',
      message:
          '將以下 ${draft.length} 項寫入 ${day.label} ${meal.label}：\n'
          '${draft.map((d) => '・${d.name} ${fmt(d.amount)}${d.unit}　${fmt(d.calories, digits: 0)} kcal').join('\n')}',
      action: '確認寫入',
    );
    if (!ok || !mounted) return;
    for (final d in draft) {
      await state.addEntry(
        state.newEntry(
          day: day,
          meal: meal,
          name: d.name,
          amount: d.amount,
          unit: d.unit,
          nutrition: Nutrition(
            calories: d.calories,
            protein: d.protein,
            fat: d.fat,
            carbs: d.carbs,
          ),
          note: 'AI 估算（${AiProviderKind.labelFor(record.provider)}）',
          aiAnalysisId: record.id,
        ),
        remember: false,
      );
    }
    await state.resolveAnalysis(record, AiStatus.confirmed);
    if (!mounted) return;
    setState(() {
      _draft = null;
      _draftRecord = null;
      _photos.clear();
      _desc.clear();
    });
    showMessage(context, '已寫入 ${draft.length} 筆飲食紀錄');
  }

  Future<void> _discardDraft() async {
    final record = _draftRecord;
    if (record != null) {
      await context.read<AppState>().resolveAnalysis(record, AiStatus.discarded);
    }
    if (mounted) {
      setState(() {
        _draft = null;
        _draftRecord = null;
      });
    }
  }

  Future<void> _editDraftItem(FoodEstimate item) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _EstimateDialog(item: item),
    );
    if (mounted) setState(() {});
  }

  Future<void> _readReport({bool camera = false}) =>
      _runAi('讀取報告中…', () async {
    final state = context.read<AppState>();
    final provider = _provider;
    final model = _model;
    final picked = await context.read<FileIo>().pickPhoto(camera: camera);
    if (picked == null) return;
    final image = _image(picked)!;
    final reading = await provider.readBodyReport(
      model: model,
      image: image,
    );
    final record = await state.recordAnalysis(
      kind: AiKind.bodyReport,
      provider: provider.id,
      model: _recordedModel(provider),
      inputText: picked.name,
      imageSha256: sha256.convert(image.bytes).toString(),
      resultJson: jsonEncode(reading.toJson()),
    );
    if (!mounted) return;
    final before = state.metrics.length;
    // Opens the normal body form pre-filled; saving there is the confirmation.
    await openAddBody(
      context,
      weightKg: reading.weightKg,
      bodyFatPct: reading.bodyFatPct,
      note: '報告讀取',
      source: 'ai_report',
      aiAnalysisId: record.id,
    );
    await state.resolveAnalysis(
      record,
      state.metrics.length > before ? AiStatus.confirmed : AiStatus.discarded,
    );
  });

  String _trendData(AppState s) {
    final b = s.body;
    final w = s.nutritionWindow();
    final avg = w.recordedAverage;
    final g = s.settings.goals;
    return [
      '體重 7/14/30 日平均(kg)：${fmt(b.weightAvg(7).average, digits: 2)} / '
          '${fmt(b.weightAvg(14).average, digits: 2)} / ${fmt(b.weightAvg(30).average, digits: 2)}',
      '週變化(kg)：${b.weeklyWeight.delta == null ? '資料不足' : signed(b.weeklyWeight.delta!, digits: 2)}',
      '最近體脂率(%)：${fmt(b.latestFat?.value)}；BMI：${fmt(b.bmi)}',
      '前 7 天（不含今天）有紀錄 ${w.recordedDays} 天；記錄日平均 熱量 ${fmt(avg?.calories, digits: 0)} kcal、'
          '蛋白質 ${fmt(avg?.protein)} g、脂肪 ${fmt(avg?.fat)} g、碳水 ${fmt(avg?.carbs)} g',
      '每日目標：${fmt(g.calories, digits: 0)} kcal、蛋白質 ${fmt(g.protein)} g、'
          '脂肪 ${fmt(g.fat)} g、碳水 ${fmt(g.carbs)} g',
    ].join('\n');
  }

  Future<void> _summarize() => _runAi('產生摘要中…', () async {
    final state = context.read<AppState>();
    final provider = _provider;
    final model = _model;
    final data = _trendData(state);
    final text = await provider.summarizeTrend(
      model: model,
      data: data,
    );
    final record = await state.recordAnalysis(
      kind: AiKind.trendSummary,
      provider: provider.id,
      model: _recordedModel(provider),
      inputText: data,
      resultJson: jsonEncode({'summary': text}),
    );
    await state.resolveAnalysis(record, AiStatus.confirmed);
    if (mounted) setState(() => _summary = text);
  });

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final auth = context.watch<ChatGptAuth>();
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final claude = context.watch<ClaudeConnection>();
    final kind = state.settings.aiProvider;
    final signedIn = auth.isSignedIn;
    final model = state.settings.aiModel;
    // Ready means: the *selected* source can take a request right now.
    final ready =
        !_busy &&
        (kind == AiProviderKind.chatgpt
            ? signedIn && model.isNotEmpty
            : claude.isReady);
    final models = _models;
    final canCamera = context.read<FileIo>().canTakePhoto;

    return PageBody(
      maxWidth: 820,
      children: [
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Text(_busyLabel ?? '處理中…'),
              ],
            ),
          ),
        const AiProviderSwitch(),
        gap,
        if (kind == AiProviderKind.claude)
          const ClaudeCard()
        else
        SectionCard(
          title: 'GPT 訂閱（ChatGPT 帳號）',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                signedIn
                    ? '已登入：${auth.accountLabel}'
                    : '使用你現有的 ChatGPT 訂閱登入來分析食物照片與文字。'
                          '這不是購買會員，也不需要另外的 API Key。',
              ),
              const SizedBox(height: 4),
              Text(
                '登入在系統瀏覽器進行（OAuth + PKCE），App 不會看到你的密碼，也不讀取 Cookie。'
                '此功能在 OpenAI 端屬於預覽，是否可用取決於你的方案資格與額度。',
                style: t.textTheme.bodySmall?.copyWith(color: muted),
              ),
              const SizedBox(height: 12),
              // Account picker: each registered account signs in with its own
              // saved registration; they are never mixed.
              if (!signedIn && !auth.signInInProgress)
                for (final r in auth.registrations.reversed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('已註冊帳號：${r.label}', style: t.textTheme.labelLarge),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            FilledButton.icon(
                              onPressed: _busy ? null : () => _signIn(r),
                              icon: const Icon(Icons.login),
                              label: const Text('Continue with ChatGPT'),
                            ),
                            TextButton(
                              onPressed: _busy ? null : () => _forget(r),
                              child: const Text('從此裝置移除'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!signedIn && !auth.signInInProgress)
                    if (auth.registrations.isEmpty)
                      FilledButton.icon(
                        onPressed: _busy ? null : _signIn,
                        icon: const Icon(Icons.login),
                        label: const Text('Continue with ChatGPT'),
                      )
                    else
                      TextButton.icon(
                        onPressed: _busy ? null : _signIn,
                        icon: const Icon(Icons.person_add_alt),
                        label: const Text('新增其他帳號'),
                      ),
                  if (auth.signInInProgress)
                    OutlinedButton(
                      onPressed: auth.cancelSignIn,
                      child: const Text('取消登入'),
                    ),
                  if (signedIn) ...[
                    FilledButton.tonalIcon(
                      onPressed: _busy ? null : _loadModels,
                      icon: const Icon(Icons.refresh),
                      label: const Text('讀取模型'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _run('登出中…', () async {
                              final revoked = await auth.signOut();
                              if (!context.mounted) return;
                              setState(() => _models = null);
                              showMessage(
                                context,
                                revoked
                                    ? '已登出並撤銷授權'
                                    : '已清除本機登入；無法確認遠端撤銷，可到 ChatGPT 設定解除連線',
                              );
                            }),
                      icon: const Icon(Icons.logout),
                      label: const Text('登出'),
                    ),
                  ],
                ],
              ),
              if (signedIn) ...[
                const SizedBox(height: 12),
                if (models != null && models.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: models.any((m) => m.slug == model)
                        ? model
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: '模型（來自此帳號的清單）'),
                    items: [
                      for (final m in models)
                        DropdownMenuItem(
                          value: m.slug,
                          child: Text(m.displayName),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      state.saveSettings(
                        state.settings.copyWith(
                          aiModel: v,
                          aiModelLabel: models
                              .firstWhere((m) => m.slug == v)
                              .displayName,
                        ),
                      );
                    },
                  )
                else
                  Text(
                    model.isEmpty
                        ? '請按「讀取模型」，從帳號可用的清單選擇模型。'
                        : '目前模型：${state.settings.aiModelLabel.isEmpty ? model : state.settings.aiModelLabel}',
                    style: t.textTheme.bodyMedium,
                  ),
              ],
            ],
          ),
        ),
        gap,
        SectionCard(
          title: '問${state.settings.persona.name}',
          child: Row(
            children: [
              const PersonaAvatar(size: 56, mood: FoxMood.happy),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('買鹹水雞、滷味、便當前，先問問各樣大概多少熱量、怎麼點比較剛好。'),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: ready ? () => _openChat(kind) : null,
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: const Text('開始聊天'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        gap,
        SectionCard(
          title: '食物分析',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _desc,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(
                  hintText: '描述吃了什麼，例如：雞腿便當一個、半碗飯、無糖豆漿 400ml',
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (canCamera)
                    FilledButton.tonalIcon(
                      onPressed: _busy || _photoRoom < 1
                          ? null
                          : () => _pickFoodPhoto(camera: true),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: Text(_photos.isEmpty ? '拍照' : '再拍一張'),
                    ),
                  OutlinedButton.icon(
                    onPressed: _busy || _photoRoom < 1 ? null : _pickFoodPhoto,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(
                      canCamera
                          ? '相簿'
                          : (_photos.isEmpty ? '選擇食物照片' : '加入照片'),
                    ),
                  ),
                  for (final (i, photo) in _photos.indexed)
                    InputChip(
                      label: Text(
                        '${_photoName(photo.name)}（${_sizeLabel(photo.bytes.length)}）',
                        overflow: TextOverflow.ellipsis,
                      ),
                      onDeleted: () => setState(() => _photos.removeAt(i)),
                    ),
                  FilledButton.icon(
                    onPressed: ready ? _analyzeFood : null,
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('開始分析'),
                  ),
                ],
              ),
              if (_photos.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SizedBox(
                    height: 120,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _photos.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.memory(
                          _photos[i].bytes,
                          height: 120,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Text('無法預覽這張圖片'),
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '同一餐最多 ${AiPrompts.maxFoodPhotos} 張照片，例如整桌菜、不同角度或營養標示。',
                  style: t.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
              if (!ready && !_busy)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    kind == AiProviderKind.chatgpt
                        ? '登入 GPT 訂閱並選擇模型後即可分析。未登入時仍可手動記錄所有資料。'
                        : claude.support.supported
                        ? 'Claude 訂閱就緒後即可分析（見上方狀態）。未就緒時仍可手動記錄所有資料。'
                        : '這個平台無法使用 Claude 訂閱分析；可改用 GPT 訂閱，或手動記錄。',
                    style: t.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
            ],
          ),
        ),
        if (_draft != null) ...[
          gap,
          SectionCard(
            title: '分析結果（尚未寫入）',
            trailing: Text(
              _draftRecord == null
                  ? ''
                  : '來源：${AiProviderKind.labelFor(_draftRecord!.provider)}',
              style: t.textTheme.labelMedium?.copyWith(color: muted),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI 估算可能有誤。請逐項檢查、點選修改，按「確認寫入」後才會成為正式飲食紀錄。',
                  style: t.textTheme.bodySmall?.copyWith(
                    color: t.colorScheme.primary,
                  ),
                ),
                for (final d in _draft!)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${d.name}　${fmt(d.amount)}${d.unit}'),
                    subtitle: Text(
                      '${fmt(d.calories, digits: 0)} kcal · 蛋白 ${fmt(d.protein)} · '
                      '脂肪 ${fmt(d.fat)} · 碳水 ${fmt(d.carbs)}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '修改',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _editDraftItem(d),
                        ),
                        IconButton(
                          tooltip: '移除',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _draft!.remove(d)),
                        ),
                      ],
                    ),
                    onTap: () => _editDraftItem(d),
                  ),
                if (_draftNotes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 8),
                    child: Text(
                      '說明：$_draftNotes',
                      style: t.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                DropdownButtonFormField<MealType?>(
                  initialValue: _draftMeal,
                  decoration: const InputDecoration(labelText: '寫入餐別'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('依目前時間自動判斷')),
                    for (final m in MealType.values)
                      DropdownMenuItem(value: m, child: Text(m.label)),
                  ],
                  onChanged: (v) => setState(() => _draftMeal = v),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: _draft!.isEmpty ? null : _confirmDraft,
                      icon: const Icon(Icons.check),
                      label: const Text('確認寫入'),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: _discardDraft,
                      child: const Text('捨棄'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        gap,
        SectionCard(
          title: '體脂報告讀取',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('選擇體脂計畫面或體組成報告的照片，AI 只讀出上面印出的體重與體脂率，不會從外觀推估。讀出後會開啟表單讓你核對，儲存才算確認。'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (canCamera)
                    FilledButton.tonalIcon(
                      onPressed: ready ? () => _readReport(camera: true) : null,
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('拍報告並讀取'),
                    ),
                  OutlinedButton.icon(
                    onPressed: ready ? _readReport : null,
                    icon: const Icon(Icons.document_scanner_outlined),
                    label: Text(canCamera ? '從相簿選報告' : '選擇報告照片並讀取'),
                  ),
                ],
              ),
            ],
          ),
        ),
        gap,
        SectionCard(
          title: '趨勢摘要',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('只把彙總後的平均與目標送給模型，不傳送逐筆紀錄。'),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: ready ? _summarize : null,
                icon: const Icon(Icons.insights),
                label: const Text('產生摘要'),
              ),
              if (_summary != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SelectableText(_summary!),
                ),
            ],
          ),
        ),
        if (state.analyses.isNotEmpty) ...[
          gap,
          SectionCard(
            title: '最近的 AI 分析',
            child: Column(
              children: [
                for (final a in state.analyses.take(8))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(a.kind.label),
                    subtitle: Text(
                      '${state.clock.dayOf(a.meta.createdAt).key} '
                      '${state.clock.timeLabel(a.meta.createdAt)} · '
                      '${AiProviderKind.labelFor(a.provider)} · ${a.model}',
                    ),
                    trailing: Text(a.status.label),
                  ),
              ],
            ),
          ),
        ],
        if (!isWide(context)) const SizedBox(height: 24),
      ],
    );
  }
}

class _EstimateDialog extends StatefulWidget {
  const _EstimateDialog({required this.item});
  final FoodEstimate item;

  @override
  State<_EstimateDialog> createState() => _EstimateDialogState();
}

class _EstimateDialogState extends State<_EstimateDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item.name);
  late final _amount = _c(widget.item.amount);
  late final _unit = TextEditingController(text: widget.item.unit);
  late final _kcal = _c(widget.item.calories);
  late final _p = _c(widget.item.protein);
  late final _f = _c(widget.item.fat);
  late final _carb = _c(widget.item.carbs);

  static TextEditingController _c(double v) =>
      TextEditingController(text: fmt(v, digits: 2));

  @override
  void dispose() {
    for (final c in [_name, _amount, _unit, _kcal, _p, _f, _carb]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    if (!_form.currentState!.validate()) return;
    double v(TextEditingController c) => Validation.parseNumber(c.text)!;
    widget.item
      ..name = _name.text.trim()
      ..amount = v(_amount)
      ..unit = _unit.text.trim()
      ..calories = v(_kcal)
      ..protein = v(_p)
      ..fat = v(_f)
      ..carbs = v(_carb);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    Widget pair(Widget a, Widget b) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Expanded(child: a), gap, Expanded(child: b)],
      ),
    );
    return AlertDialog(
      title: const Text('修改估算'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: '食物名稱'),
                  validator: (v) => Validation.name(v, label: '食物名稱'),
                ),
                pair(
                  NumberField(
                    controller: _amount,
                    label: '份量',
                    validator: Validation.amount,
                  ),
                  TextFormField(
                    controller: _unit,
                    decoration: const InputDecoration(labelText: '單位'),
                    validator: Validation.unit,
                  ),
                ),
                pair(
                  NumberField(
                    controller: _kcal,
                    label: '熱量',
                    suffix: 'kcal',
                    validator: Validation.calories,
                  ),
                  NumberField(
                    controller: _p,
                    label: '蛋白質',
                    suffix: 'g',
                    validator: (v) => Validation.macro(v, '蛋白質'),
                  ),
                ),
                pair(
                  NumberField(
                    controller: _f,
                    label: '脂肪',
                    suffix: 'g',
                    validator: (v) => Validation.macro(v, '脂肪'),
                  ),
                  NumberField(
                    controller: _carb,
                    label: '碳水',
                    suffix: 'g',
                    last: true,
                    validator: (v) => Validation.macro(v, '碳水'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _apply, child: const Text('套用')),
      ],
    );
  }
}
