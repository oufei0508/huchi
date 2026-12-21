import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_info.dart';
import '../../app/app_state.dart';
import '../../core/models/app_settings.dart';
import '../../core/services/backup_service.dart';
import '../../core/services/csv_export.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/file_io.dart';
import '../../core/services/goal_linker.dart';
import '../../core/services/update_check.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import '../../widgets/fox_mascot.dart';
import '../../widgets/update_banner.dart';
import '../ai/provider_cards.dart';
import '../cloud/cloud_section.dart';
import '../me/me_sections.dart';
import '../me/support_card.dart';
import 'reminder_section.dart';
import '../cloud/recovery_store.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _form = GlobalKey<FormState>();
  final _cloudKey = GlobalKey();
  final _name = TextEditingController();
  final _height = TextEditingController();
  final _kcal = TextEditingController();
  final _protein = TextEditingController();
  final _fat = TextEditingController();
  final _carbs = TextEditingController();

  /// Full-precision goals. Text fields show two decimals; linkage always
  /// computes from this object, never from the rounded text of other fields.
  late MacroGoals _goals;
  late String _zone;
  late int _cutoff;
  bool _dirty = false;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Runs again whenever AppState notifies (e.g. after a restore); reload the
    // form unless the user has unsaved edits.
    final s = context.read<AppState>();
    if (!_loaded || (!_dirty && !identical(s.settings, _seen))) {
      _loadFrom(s);
      _loaded = true;
    }
  }

  AppSettings? _seen;

  void _loadFrom(AppState s) {
    _name.text = s.profile.displayName;
    _height.text = s.profile.heightCm == null ? '' : fmt(s.profile.heightCm, digits: 1);
    _goals = s.settings.goals;
    _kcal.text = fmt2(_goals.calories);
    _protein.text = fmt2(_goals.protein);
    _fat.text = fmt2(_goals.fat);
    _carbs.text = fmt2(_goals.carbs);
    _zone = s.settings.timeZone;
    _cutoff = s.settings.dayCutoffMinutes;
    _dirty = false;
    _seen = s.settings;
  }

  @override
  void dispose() {
    for (final c in [_name, _height, _kcal, _protein, _fat, _carbs]) {
      c.dispose();
    }
    super.dispose();
  }

  /// A macro changed: calories follow (P×4 + F×9 + C×4).
  void _macroEdited(String text, MacroGoals Function(double) apply) {
    final v = Validation.parseNumber(text);
    setState(() {
      _dirty = true;
      if (v == null || v < 0 || v > 2000) return;
      _goals = apply(v);
      _kcal.text = fmt2(_goals.calories);
    });
  }

  /// Calories changed: the three macros scale by their current ratio.
  void _caloriesEdited(String text) {
    final v = Validation.parseNumber(text);
    setState(() {
      _dirty = true;
      if (v == null || v < 0 || v > 20000) return;
      _goals = _goals.withCalories(v);
      _protein.text = fmt2(_goals.protein);
      _fat.text = fmt2(_goals.fat);
      _carbs.text = fmt2(_goals.carbs);
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) {
      showMessage(context, '請先修正標示的欄位');
      return;
    }
    final state = context.read<AppState>();
    await state.saveProfile(
      name: _name.text.trim(),
      heightCm: Validation.parseNumber(_height.text),
    );
    await state.saveSettings(
      state.settings.copyWith(
        goals: _goals,
        timeZone: _zone,
        dayCutoffMinutes: _cutoff,
      ),
    );
    if (!mounted) return;
    setState(() => _dirty = false);
    showMessage(context, '設定已儲存');
  }

  Future<void> _pickZone() async {
    final z = await showDialog<String>(
      context: context,
      builder: (_) => _ZoneDialog(current: _zone),
    );
    if (z != null) {
      setState(() {
        _zone = z;
        _dirty = true;
      });
    }
  }

  Future<void> _pickCutoff() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _cutoff ~/ 60, minute: _cutoff % 60),
      helpText: '每日結算時間',
    );
    if (t != null) {
      setState(() {
        _cutoff = t.hour * 60 + t.minute;
        _dirty = true;
      });
    }
  }

  String get _dateTag => context.read<AppState>().today.key.replaceAll('-', '');

  Future<void> _exportJson() async {
    final state = context.read<AppState>();
    final io = context.read<FileIo>();
    final bytes = await state.backup.exportBytes();
    final ok = await io.save('shiji-backup-$_dateTag.json', bytes, 'application/json');
    if (mounted && ok) showMessage(context, '已匯出完整 JSON 備份');
  }

  Future<void> _importJson() async {
    final f = await context.read<FileIo>().pickJson();
    if (f == null || !mounted) return;
    final BackupBundle bundle;
    try {
      bundle = BackupService.parse(f.bytes);
    } on BackupException catch (e) {
      showMessage(context, '${e.message}（本機資料未變更）');
      return;
    }
    await confirmAndRestore(context, bundle, source: f.name);
    if (mounted) setState(() => _loadFrom(context.read<AppState>()));
  }

  Future<void> _restoreRecovery() async {
    final copy = await context.read<RecoveryStore>().latest();
    if (!mounted) return;
    if (copy == null) {
      showMessage(context, '沒有本機復原副本（尚未做過還原）');
      return;
    }
    final BackupBundle bundle;
    try {
      bundle = BackupService.parse(copy.bytes);
    } on BackupException catch (e) {
      showMessage(context, '復原副本已損壞：${e.message}');
      return;
    }
    final l = copy.savedAt.toLocal();
    await confirmAndRestore(
      context,
      bundle,
      source: '上次還原前的本機副本（${l.year}/${l.month}/${l.day} '
          '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}）',
    );
    if (mounted) setState(() => _loadFrom(context.read<AppState>()));
  }

  Future<void> _exportCsv(bool food) async {
    final state = context.read<AppState>();
    final bytes = food
        ? CsvExport.foodEntries(state.entries, state.clock)
        : CsvExport.bodyMetrics(
            state.metrics,
            state.clock,
            state.profile.heightCm,
          );
    final ok = await context.read<FileIo>().save(
      'shiji-${food ? 'food' : 'body'}-$_dateTag.csv',
      bytes,
      'text/csv',
    );
    if (mounted && ok) showMessage(context, '已匯出 CSV');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final share = _goals.energyShare;
    final cutoffLabel =
        '${(_cutoff ~/ 60).toString().padLeft(2, '0')}:${(_cutoff % 60).toString().padLeft(2, '0')}';

    Widget row2(Widget a, Widget b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Expanded(child: a), gap, Expanded(child: b)],
    );

    return PageBody(
      maxWidth: 820,
      children: [
        MeSections(
          onOpenCloud: () {
            final c = _cloudKey.currentContext;
            if (c != null) {
              Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300));
            }
          },
        ),
        gap,
        Text(
          '設定',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        gap,
        Form(
          key: _form,
          child: Column(
            children: [
              SectionCard(
                title: '個人資料',
                child: row2(
                  TextFormField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: '稱呼（選填）'),
                    validator: (v) =>
                        (v?.length ?? 0) > 30 ? '最多 30 個字' : null,
                    onChanged: (_) => setState(() => _dirty = true),
                  ),
                  NumberField(
                    controller: _height,
                    label: '身高',
                    suffix: 'cm',
                    helper: '用於計算 BMI',
                    validator: Validation.height,
                    onChanged: (_) => setState(() => _dirty = true),
                  ),
                ),
              ),
              gap,
              SectionCard(
                title: '每日營養目標',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '雙向連動：改蛋白質／脂肪／碳水，熱量依 4／9／4 kcal/g 重算；'
                      '改熱量，三項克數依目前比例一起調整。畫面顯示兩位小數，儲存保留完整精度。',
                      style: t.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                    gap,
                    row2(
                      NumberField(
                        key: const Key('goal-calories'),
                        controller: _kcal,
                        label: '熱量',
                        suffix: 'kcal',
                        validator: Validation.goalCalories,
                        onChanged: _caloriesEdited,
                      ),
                      NumberField(
                        key: const Key('goal-protein'),
                        controller: _protein,
                        label: '蛋白質',
                        suffix: 'g',
                        validator: (v) => Validation.goalMacro(v, '蛋白質目標'),
                        onChanged: (v) => _macroEdited(v, _goals.withProtein),
                      ),
                    ),
                    gap,
                    row2(
                      NumberField(
                        key: const Key('goal-fat'),
                        controller: _fat,
                        label: '脂肪',
                        suffix: 'g',
                        validator: (v) => Validation.goalMacro(v, '脂肪目標'),
                        onChanged: (v) => _macroEdited(v, _goals.withFat),
                      ),
                      NumberField(
                        key: const Key('goal-carbs'),
                        controller: _carbs,
                        label: '碳水',
                        suffix: 'g',
                        validator: (v) => Validation.goalMacro(v, '碳水目標'),
                        onChanged: (v) => _macroEdited(v, _goals.withCarbs),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '熱量占比：蛋白質 ${fmt(share.protein * 100, digits: 0)}% · '
                      '脂肪 ${fmt(share.fat * 100, digits: 0)}% · '
                      '碳水 ${fmt(share.carbs * 100, digits: 0)}%',
                      style: t.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              gap,
              const ReminderSection(),
              gap,
              SectionCard(
                title: '每日結算',
                child: Column(
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.public),
                      title: const Text('時區（IANA）'),
                      subtitle: Text(_zone),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _pickZone,
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.nightlight_outlined),
                      title: const Text('每日結算時間'),
                      subtitle: Text(
                        '$cutoffLabel 之前的紀錄算在前一天'
                        '${_cutoff == 0 ? '（午夜換日）' : ''}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _pickCutoff,
                    ),
                  ],
                ),
              ),
              gap,
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('儲存設定'),
                  ),
                  const SizedBox(width: 12),
                  if (_dirty)
                    Text('有尚未儲存的變更', style: TextStyle(color: t.colorScheme.error)),
                ],
              ),
            ],
          ),
        ),
        gap,
        SectionCard(
          title: '外觀',
          child: SegmentedButton<AppThemeMode>(
            showSelectedIcon: false,
            segments: [
              for (final m in AppThemeMode.values)
                ButtonSegment(value: m, label: Text(m.label)),
            ],
            selected: {state.settings.themeMode},
            onSelectionChanged: (s) =>
                state.saveSettings(state.settings.copyWith(themeMode: s.first)),
          ),
        ),
        gap,
        SectionCard(
          title: '備份、還原與匯出',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'JSON 是完整備份，可在 Windows 與 Android 之間互相還原（整份取代，不是合併）。'
                'CSV 僅供試算表分析，不能用來還原。兩者都不含登入憑證。'
                '${defaultTargetPlatform == TargetPlatform.android ? '\n\nAndroid 另會透過手機的 Google 備份，自動把紀錄存到你的 Google 帳號（約每天一次，只保留最新一份）；'
                    '換手機登入同一帳號並還原後再裝狐吃，紀錄就會回來，登入則需重新進行。' : ''}',
                style: t.textTheme.bodySmall?.copyWith(color: muted),
              ),
              gap,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _exportJson,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('匯出 JSON 備份'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _importJson,
                    icon: const Icon(Icons.restore),
                    label: const Text('從 JSON 還原'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _restoreRecovery,
                    icon: const Icon(Icons.history),
                    label: const Text('還原上次本機副本'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _exportCsv(true),
                    icon: const Icon(Icons.table_view_outlined),
                    label: const Text('飲食 CSV'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _exportCsv(false),
                    icon: const Icon(Icons.table_view_outlined),
                    label: const Text('體態 CSV'),
                  ),
                ],
              ),
            ],
          ),
        ),
        gap,
        // Same control as on the AI page; sign-in and models are managed there.
        const AiProviderSwitch(),
        gap,
        CloudSection(key: _cloudKey),
        gap,
        const SectionCard(
          title: '使用說明',
          padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: _Help(),
        ),
        gap,
        SectionCard(
          title: '關於',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const FoxLogo(size: 40),
                  const SizedBox(width: 12),
                  Text(
                    '${AppInfo.name}　${AppInfo.version}',
                    style: t.textTheme.titleMedium,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '資料存放在這台裝置的 SQLite，所有紀錄、圖表與計算都可離線使用；'
                '只有 AI、條碼查詢、Google 雲端備份與檢查新版需要網路。本程式提供的是紀錄與計算工具，不是醫療建議。',
                style: t.textTheme.bodySmall?.copyWith(color: muted),
              ),
              const _UpdateRow(),
              const SizedBox(height: 8),
              Text(
                '程式碼以 MIT 授權公開；小狐狸的圖保留所有權利。',
                style: t.textTheme.bodySmall?.copyWith(color: muted),
              ),
              TextButton.icon(
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: AppInfo.name,
                  applicationVersion: AppInfo.version,
                  applicationLegalese: 'Copyright © 2026 Oufei\n程式碼：MIT 授權\n小狐狸的圖：保留所有權利',
                ),
                icon: const Icon(Icons.description_outlined),
                label: const Text('開放原始碼授權'),
              ),
            ],
          ),
        ),
        const SupportCard(),
        if (!isWide(context)) const SizedBox(height: 24),
      ],
    );
  }
}

/// 「檢查新版」 in 「關於」: the automatic check and a manual one.
class _UpdateRow extends StatelessWidget {
  const _UpdateRow();

  Future<void> _check(BuildContext context) async {
    final update = context.read<UpdateCheck>();
    final found = await update.check();
    if (!context.mounted) return;
    showMessage(context, switch (found) {
      true => '有新版 ${update.newer}，按「下載新版」前往',
      false => '已經是最新版',
      null => '現在查不到，請確認網路後再試',
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final update = context.watch<UpdateCheck>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('自動檢查新版'),
          subtitle: const Text('開啟 App 時向 GitHub 查一次版本，不傳送任何個人資料'),
          value: state.settings.checkUpdates,
          onChanged: (v) => state.saveSettings(state.settings.copyWith(checkUpdates: v)),
        ),
        if (update.newer != null)
          FilledButton.icon(
            onPressed: () => openReleasePage(context),
            icon: const Icon(Icons.system_update_alt),
            label: Text('下載新版 ${update.newer}'),
          )
        else
          OutlinedButton.icon(
            onPressed: update.checking ? null : () => _check(context),
            icon: const Icon(Icons.refresh),
            label: Text(update.checking ? '檢查中…' : '檢查新版'),
          ),
      ],
    );
  }
}

class _Help extends StatelessWidget {
  const _Help();

  static const _topics = [
    (
      '快速記錄飲食',
      '按「新增飲食」，輸入名稱、份量與整份的熱量／三大營養素。鍵盤的「下一步」會依序跳欄。'
          '上方「常用」「最近」可一鍵帶入；輸入名稱的一部分（如「雞胸」）會列出食品庫的項目。'
          '帶入後只改份量，營養會按比例換算。沒有包裝標示時，可填三大營養素再按「由營養素估算熱量」。',
    ),
    (
      '補登與複製',
      '在飲食頁用左右箭頭或日期選擇切到要補登的日期，再新增即可；手機底部的新增按鈕會沿用該日期與餐別。'
          '右上選單可「複製前一天」「複製上一餐」，會先顯示筆數與合計並可指定餐別；每筆紀錄的選單可「複製一筆」。',
    ),
    (
      '常吃組合',
      '常一起吃的東西（例如蛋餅＋豆漿）記過一次後，按那一餐標題旁的書籤圖示就能存成組合。'
          '之後在「新增飲食」上方的「組合」點一下，整組一次加入。改名或刪除在飲食頁右上選單的「常吃組合」。',
    ),
    (
      '體重、體脂、BMI',
      '同一天量多次會先取當日平均，再計算 7／14／30 日平均與週比較；沒量的日子不補 0、也不沿用前值。'
          'BMI＝體重(kg)÷身高(m)²；脂肪量＝體重×體脂率。體脂率請輸入體脂計或報告上的量測值。',
    ),
    (
      '每日結算時間與時區',
      '設定頁可選 IANA 時區與每日結算時間。例如設成 04:00，凌晨 2 點吃的宵夜會算在前一天。'
          '變更後，所有歷史紀錄會依新的規則重新歸日，原始時間不會被改動。',
    ),
    (
      '營養目標連動',
      '改任何一項克數，熱量自動以 蛋白質×4＋脂肪×9＋碳水×4 重算；改熱量，三項克數按原比例縮放。'
          '按「儲存設定」後首頁的完成率與剩餘／超出量立即更新。',
    ),
    (
      'AI 分析',
      '在 AI 頁或設定頁選擇分析來源：「GPT 訂閱」以 ChatGPT 帳號在瀏覽器登入並讀取模型；'
          '「Claude 訂閱」使用這台電腦上已登入的官方 Claude Code（目前只有 Windows 版可用）。'
          '兩者各自登入、可隨時切換，失敗時不會自動改用另一個。'
          '結果只是草稿，可逐項修改，按「確認寫入」才會存成正式紀錄；體脂報告讀取同樣要你核對後儲存。'
          '聊天的回答下方按「記到今天」，會把那則回答整理成清單，核對後直接寫入今天。',
    ),
    (
      '備份與跨裝置',
      '「匯出 JSON 備份」可把全部資料帶到另一台裝置「從 JSON 還原」。也可設定 Google Drive 雲端備份，'
          '在兩台裝置登入同一個 Google 帳號上傳／下載。還原一律先驗證、再保存本機復原副本、最後整份取代。',
    ),
  ];

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (title, body) in _topics)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          title: Text(title),
          childrenPadding: const EdgeInsets.only(bottom: 12),
          expandedAlignment: Alignment.centerLeft,
          children: [Text(body)],
        ),
    ],
  );
}

class _ZoneDialog extends StatefulWidget {
  const _ZoneDialog({required this.current});
  final String current;

  @override
  State<_ZoneDialog> createState() => _ZoneDialogState();
}

class _ZoneDialogState extends State<_ZoneDialog> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase().replaceAll(' ', '_');
    final zones = DayClock.zoneNames
        .where((z) => q.isEmpty || z.toLowerCase().contains(q))
        .toList();
    return AlertDialog(
      title: const Text('選擇時區'),
      content: SizedBox(
        width: 420,
        height: 440,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '例如 Taipei、Tokyo、UTC',
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: zones.length,
                itemBuilder: (_, i) => ListTile(
                  dense: true,
                  title: Text(zones[i]),
                  selected: zones[i] == widget.current,
                  onTap: () => Navigator.pop(context, zones[i]),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ],
    );
  }
}
