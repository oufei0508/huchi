import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/services/backup_service.dart';
import '../../core/services/file_io.dart';
import '../../widgets/common.dart';
import '../auth/oauth_support.dart';
import 'cloud_sync.dart';
import 'drive_backup_repository.dart';
import 'google_auth.dart';

String _stamp(DateTime utc) {
  final l = utc.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}/${two(l.month)}/${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}

String _size(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).toStringAsFixed(1)} KB'
    : '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';

/// Shows what a validated backup contains and asks before replacing local
/// data. Used for local JSON files, cloud versions and recovery copies.
Future<void> confirmAndRestore(
  BuildContext context,
  BackupBundle bundle, {
  required String source,
}) async {
  final state = context.read<AppState>();
  final ok = await confirm(
    context,
    title: '取代本機資料並還原？',
    message:
        '來源：$source\n'
        '${bundle.exportedAt == null ? '' : '備份時間：${_stamp(bundle.exportedAt!.toUtc())}\n'}'
        '內容：${bundle.summary}\n\n'
        '這是「整份取代」，不是合併：目前這台裝置的紀錄、設定與目標都會被備份內容取代。'
        '還原前會先自動保存一份本機復原副本。登入憑證不受影響。',
    action: '取代並還原',
    destructive: true,
  );
  if (!ok || !context.mounted) return;
  try {
    await state.restoreBackup(bundle);
    if (context.mounted) showMessage(context, '還原完成：${bundle.summary}');
  } catch (e) {
    if (context.mounted) showMessage(context, '還原失敗，本機資料未變更：$e');
  }
}

/// Google Drive (appDataFolder) backup: configure, sign in, upload, list
/// versions, download, verify and restore after confirmation.
class CloudSection extends StatefulWidget {
  const CloudSection({super.key});

  @override
  State<CloudSection> createState() => _CloudSectionState();
}

class _CloudSectionState extends State<CloudSection> {
  bool _busy = false;
  String? _status;
  List<CloudBackupInfo>? _backups;

  Future<void> _run(String label, Future<void> Function() task) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = label;
    });
    String? message;
    try {
      await task();
    } on OAuthException catch (e) {
      message = e.message;
    } on CloudException catch (e) {
      message = e.message;
    } on BackupException catch (e) {
      message = e.message;
    } on SocketException {
      message = '無法連線，請檢查網路。離線時仍可使用本機 JSON 備份。';
    } catch (e) {
      message = '發生錯誤：$e';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = null;
    });
    if (message != null) showMessage(context, message);
  }

  Future<void> _refresh() => _run('讀取雲端備份清單…', () async {
    final list = await context.read<CloudBackupRepository>().list();
    if (mounted) setState(() => _backups = list);
  });

  Future<void> _open(CloudBackupInfo info) async {
    BackupBundle? bundle;
    Uint8List? bytes;
    await _run('下載並校驗中…', () async {
      final data = await context.read<CloudBackupRepository>().download(info);
      bundle = BackupService.parse(data); // full validation, nothing written
      bytes = data;
    });
    final b = bundle;
    if (b == null || bytes == null || !mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('備份已下載並通過校驗'),
        content: Text(
          '${info.name}\n建立：${_stamp(info.createdAt)}　${_size(info.size)}\n'
          'SHA-256：${info.sha256.substring(0, 16)}…\n\n內容：${b.summary}\n\n'
          '目前尚未變更本機資料。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('存成 JSON'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'restore'),
            child: const Text('還原…'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'save') {
      final saved = await context.read<FileIo>().save(
        info.name,
        bytes!,
        'application/json',
      );
      if (mounted && saved) showMessage(context, '已存成 JSON');
    } else if (choice == 'restore') {
      await confirmAndRestore(context, b, source: 'Google Drive：${info.name}');
    }
  }

  Widget _syncPanel(CloudSync sync, ThemeData t) {
    final err = sync.lastError;
    final status = sync.syncing
        ? '同步中…'
        : err != null
        ? '上次同步失敗：$err'
        : sync.lastSuccess != null
        ? '上次同步：${_stamp(sync.lastSuccess!)}'
        : sync.enabled
        ? '等待第一次同步'
        : '關閉中：只在你按「立即同步」時上傳';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('自動同步至 Google 雲端硬碟'),
          subtitle: Row(
            children: [
              if (err != null && !sync.syncing) ...[
                Icon(Icons.error_outline, size: 16, color: t.colorScheme.error),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(
                  status,
                  style: TextStyle(
                    color: err != null && !sync.syncing ? t.colorScheme.error : null,
                  ),
                ),
              ),
            ],
          ),
          value: sync.enabled,
          onChanged: _busy || sync.syncing ? null : (v) => sync.setEnabled(v),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: _busy || sync.syncing
                  ? null
                  : () async {
                      final ok = await sync.syncNow(force: true);
                      if (mounted && ok) showMessage(context, '已同步到 Google 雲端硬碟');
                    },
              icon: const Icon(Icons.cloud_sync_outlined),
              label: Text(err != null ? '重試同步' : '立即同步'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _refresh,
              icon: const Icon(Icons.cloud_download_outlined),
              label: const Text('還原雲端備份'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<GoogleAuth>();
    final sync = context.watch<CloudSync>();
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final backups = _backups;
    return SectionCard(
      title: 'Google Drive 雲端備份',
      trailing: _busy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _status ??
                (!auth.isConfigured
                    ? '尚未設定。需要你自己的 Google Cloud OAuth 用戶端（見 GOOGLE_DRIVE_SETUP.md）。'
                    : auth.isSignedIn
                    ? '已登入：${auth.accountEmail}'
                    : '登入 Google 後，紀錄可以自動備份到你的雲端硬碟。'),
          ),
          const SizedBox(height: 4),
          Text(
            '備份存放在 Drive 的 App 專用空間，只有這個 App 看得到，最多保留最近 10 份。'
            '還原時先下載並校驗大小與 SHA-256，確認後才會取代本機資料。',
            style: t.textTheme.bodySmall?.copyWith(color: muted),
          ),
          if (auth.isSignedIn) ...[
            const SizedBox(height: 4),
            _syncPanel(sync, t),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!auth.hasBuiltInConfig)
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          builder: (_) => _ConfigDialog(auth: auth),
                        ),
                  icon: const Icon(Icons.tune),
                  label: const Text('Google 雲端設定'),
                ),
              if (auth.isConfigured && !auth.isSignedIn)
                FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run('等待 Google 登入…', auth.signIn),
                  icon: const Icon(Icons.login),
                  label: const Text('使用 Google 帳號登入'),
                ),
              if (auth.isSignedIn) ...[
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run('登出中…', () async {
                          await auth.signOut();
                          if (mounted) setState(() => _backups = null);
                        }),
                  child: const Text('登出 Google'),
                ),
              ],
            ],
          ),
          if (backups != null) ...[
            const SizedBox(height: 8),
            if (backups.isEmpty)
              Text('雲端沒有備份。請確認兩台裝置使用同一個 Google 帳號與同一個 Cloud 專案。',
                  style: t.textTheme.bodySmall)
            else
              for (final b in backups.take(30))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.description_outlined),
                  title: Text(_stamp(b.createdAt)),
                  subtitle: Text(
                    '${_size(b.size)}${b.device.isEmpty ? '' : ' · ${b.device}'} · ${b.name}',
                  ),
                  trailing: const Icon(Icons.download_outlined),
                  onTap: _busy ? null : () => _open(b),
                ),
          ],
        ],
      ),
    );
  }
}

class _ConfigDialog extends StatefulWidget {
  const _ConfigDialog({required this.auth});
  final GoogleAuth auth;

  @override
  State<_ConfigDialog> createState() => _ConfigDialogState();
}

class _ConfigDialogState extends State<_ConfigDialog> {
  late final _id = TextEditingController(
    text: widget.auth.config.desktopClientId,
  );
  late final _secret = TextEditingController(
    text: widget.auth.config.desktopClientSecret,
  );
  late final _web = TextEditingController(text: widget.auth.config.webClientId);
  final _form = GlobalKey<FormState>();
  bool get _android => widget.auth is AndroidGoogleAuth;

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    _web.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final f = await context.read<FileIo>().pickJson();
    if (f == null || !mounted) return;
    try {
      final c = GoogleOAuthConfig.fromDesktopClientFile(
        utf8.decode(f.bytes, allowMalformed: true),
      );
      setState(() {
        _id.text = c.desktopClientId;
        _secret.text = c.desktopClientSecret;
      });
    } on OAuthException catch (e) {
      showMessage(context, e.message);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await widget.auth.saveConfig(
      GoogleOAuthConfig(
        desktopClientId: _id.text.trim(),
        desktopClientSecret: _secret.text.trim(),
        webClientId: _web.text.trim(),
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  static String? _clientId(String? v) {
    final s = v?.trim() ?? '';
    if (s.isEmpty) return '請輸入 Client ID';
    return GoogleOAuthConfig.looksLikeClientId(s)
        ? null
        : '格式應為 xxxx.apps.googleusercontent.com';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Google 雲端設定'),
    content: SizedBox(
      width: 460,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _android
                ? [
                    const Text(
                      '貼上同一個 Google Cloud 專案中「Web application」用戶端的 Client ID。'
                      '另需在該專案建立 Android 用戶端並登記本 APK 的套件名稱與簽章 SHA-1。',
                    ),
                    gap,
                    TextFormField(
                      controller: _web,
                      decoration: const InputDecoration(labelText: 'Web Client ID'),
                      validator: _clientId,
                    ),
                  ]
                : [
                    const Text('匯入 Google Cloud「電腦版應用程式」OAuth 用戶端的 JSON，或手動填寫。設定只存在這台裝置的安全儲存。'),
                    gap,
                    OutlinedButton.icon(
                      onPressed: _import,
                      icon: const Icon(Icons.file_open_outlined),
                      label: const Text('匯入 Google Desktop OAuth JSON'),
                    ),
                    gap,
                    TextFormField(
                      controller: _id,
                      decoration: const InputDecoration(
                        labelText: 'Desktop Client ID',
                      ),
                      validator: _clientId,
                    ),
                    gap,
                    TextFormField(
                      controller: _secret,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Client Secret'),
                      validator: (v) =>
                          (v?.trim().isEmpty ?? true) ? '請輸入 Client Secret' : null,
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
      FilledButton(onPressed: _save, child: const Text('儲存')),
    ],
  );
}
