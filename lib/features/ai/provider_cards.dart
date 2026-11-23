import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/app_settings.dart';
import '../../widgets/common.dart';
import '../auth/chatgpt_auth.dart';
import 'ai_provider.dart';
import 'claude/claude_provider.dart';

/// One-line status of a provider, for the switch and the settings page.
String providerStatus(BuildContext context, AiProviderKind kind) {
  if (kind == AiProviderKind.chatgpt) {
    final auth = context.watch<ChatGptAuth>();
    return auth.isSignedIn ? '已登入：${auth.accountLabel}' : '尚未登入';
  }
  final c = context.watch<ClaudeConnection>();
  return switch (c.state) {
    ClaudeState.unsupported => '此平台尚未支援',
    ClaudeState.unknown => c.checking ? '檢查中…' : '尚未檢查',
    ClaudeState.cliMissing => '找不到 Claude Code',
    ClaudeState.notLoggedIn => '尚未登入 Claude Code',
    ClaudeState.separateBilling => '已停用（偵測到另行計費的登入方式）',
    ClaudeState.error => '無法執行 Claude Code',
    ClaudeState.ready =>
      '已登入${c.auth?.email == null ? '' : '：${c.auth!.email}'}'
          '${c.auth?.subscriptionType == null ? '' : '（${c.auth!.subscriptionType}）'}',
  };
}

/// Chooses between 「GPT 訂閱」 and 「Claude 訂閱」. Switching changes only the
/// selection: both sign-ins, both model choices and all records stay.
class AiProviderSwitch extends StatelessWidget {
  const AiProviderSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final kind = state.settings.aiProvider;
    return SectionCard(
      title: 'AI 分析來源',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<AiProviderKind>(
            showSelectedIcon: false,
            segments: [
              for (final k in AiProviderKind.values)
                ButtonSegment(value: k, label: Text(k.label)),
            ],
            selected: {kind},
            onSelectionChanged: (s) async {
              final connection = context.read<ClaudeConnection>();
              await state.saveSettings(
                state.settings.copyWith(aiProvider: s.first),
              );
              if (s.first == AiProviderKind.claude &&
                  connection.state == ClaudeState.unknown) {
                await connection.refresh();
              }
            },
          ),
          const SizedBox(height: 8),
          for (final k in AiProviderKind.values)
            Text(
              '${k.label}：${providerStatus(context, k)}',
              style: t.textTheme.bodySmall?.copyWith(
                color: k == kind ? t.colorScheme.onSurface : muted,
                fontWeight: k == kind ? FontWeight.w600 : null,
              ),
            ),
          const SizedBox(height: 4),
          Text(
            '兩個來源各自登入、互不影響；分析只會送往目前選擇的來源，失敗時不會自動改用另一個。'
            '兩者都使用你既有的訂閱額度，本程式不使用另外計費的 API Key。',
            style: t.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}

/// Status and controls for the Claude plan path. Sign-in itself always
/// happens inside Claude Code; this card only shows what Claude Code reports.
class ClaudeCard extends StatefulWidget {
  const ClaudeCard({super.key});

  @override
  State<ClaudeCard> createState() => _ClaudeCardState();
}

class _ClaudeCardState extends State<ClaudeCard> {
  final _path = TextEditingController();
  bool _pathLoaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = context.read<ClaudeConnection>();
      if (c.state == ClaudeState.unknown && !c.checking) c.refresh();
    });
  }

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on AiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (e) {
      if (mounted) showMessage(context, '無法開啟終端機：$e');
    }
  }

  Future<void> _logout(ClaudeConnection c) async {
    final ok = await confirm(
      context,
      title: '登出 Claude Code',
      message:
          '這會在終端機執行 claude auth logout，把這台電腦上的 Claude Code 整個登出'
          '（不只是狐吃）。GPT 訂閱的登入與所有紀錄不受影響。',
      action: '開啟終端機登出',
    );
    if (ok) await _guard(c.openLogout);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final c = context.watch<ClaudeConnection>();
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    if (!_pathLoaded) {
      _path.text = c.customPath;
      _pathLoaded = true;
    }

    if (!c.support.supported) {
      return SectionCard(
        title: 'Claude 訂閱',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(c.support.reason),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: () => state.saveSettings(
                state.settings.copyWith(aiProvider: AiProviderKind.chatgpt),
              ),
              child: const Text('改用 GPT 訂閱'),
            ),
          ],
        ),
      );
    }

    final model = state.settings.claudeModel;
    const models = ClaudeSubscriptionProvider.models;
    return SectionCard(
      title: 'Claude 訂閱（經由這台電腦的 Claude Code）',
      trailing: c.checking
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            switch (c.state) {
              ClaudeState.ready => '可以使用。${providerStatus(context, AiProviderKind.claude)}',
              ClaudeState.unknown => '正在檢查 Claude Code…',
              _ => c.problem ?? providerStatus(context, AiProviderKind.claude),
            },
            style: c.state == ClaudeState.separateBilling
                ? TextStyle(color: t.colorScheme.error)
                : null,
          ),
          if (c.version != null)
            Text(
              'Claude Code ${c.version}　${c.executable}',
              style: t.textTheme.bodySmall?.copyWith(color: muted),
            ),
          const SizedBox(height: 4),
          Text(
            '狐吃會在這台電腦執行官方的 Claude Code（claude -p）來分析，用量計入你的 Claude 訂閱。'
            '登入在 Claude Code 內完成，狐吃不會讀取或保存你的 Claude 憑證，也不會使用 API Key。',
            style: t.textTheme.bodySmall?.copyWith(color: muted),
          ),
          if (c.state == ClaudeState.cliMissing) ...[
            const SizedBox(height: 8),
            const SelectableText(
              '安裝方式（擇一，在 PowerShell 執行）：\n'
              '  winget install Anthropic.ClaudeCode\n'
              '  irm https://claude.ai/install.ps1 | iex\n'
              '安裝後開新的終端機執行 claude auth login，以 Claude 訂閱帳號登入，再回來按「重新檢查」。',
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: c.checking ? null : c.refresh,
                icon: const Icon(Icons.refresh),
                label: const Text('重新檢查'),
              ),
              if (c.executable != null &&
                  (c.state == ClaudeState.notLoggedIn ||
                      c.state == ClaudeState.separateBilling))
                FilledButton.icon(
                  onPressed: () => _guard(c.openLogin),
                  icon: const Icon(Icons.terminal),
                  label: const Text('在終端機登入 Claude Code'),
                ),
              if (c.state == ClaudeState.ready)
                OutlinedButton.icon(
                  onPressed: () => _logout(c),
                  icon: const Icon(Icons.logout),
                  label: const Text('登出 Claude Code'),
                ),
            ],
          ),
          if (c.state == ClaudeState.notLoggedIn)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '按下後會開啟終端機執行 claude auth login，並在瀏覽器完成 Anthropic 的登入。完成後回來按「重新檢查」。',
                style: t.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: models.any((m) => m.slug == model) ? model : null,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: '模型（Claude Code 的模型別名）',
              helperText: models.any((m) => m.slug == model)
                  ? null
                  : '目前使用自訂模型：$model',
            ),
            items: [
              for (final m in models)
                DropdownMenuItem(value: m.slug, child: Text(m.displayName)),
            ],
            onChanged: (v) {
              if (v != null) {
                state.saveSettings(state.settings.copyWith(claudeModel: v));
              }
            },
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            title: Text('進階：指定 claude.exe 的位置', style: t.textTheme.bodyMedium),
            childrenPadding: const EdgeInsets.only(bottom: 8),
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _path,
                      decoration: const InputDecoration(
                        hintText: '留空＝自動尋找（PATH、原生安裝、winget、npm）',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: () => c.setCustomPath(_path.text),
                    child: const Text('套用'),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
