import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/reminders.dart';
import '../../core/services/reminder_scheduler.dart';
import '../../widgets/common.dart';

/// Daily reminders for meals and weighing (phones).
class ReminderSection extends StatelessWidget {
  const ReminderSection({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.watch<ReminderService>();
    final r = context.select<AppState, Reminders>((s) => s.settings.reminders);
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    if (!service.supported) {
      return SectionCard(
        title: '提醒',
        child: Text(
          '電腦版不支援提醒通知；請在手機上設定，提醒會在手機上跳出。',
          style: t.textTheme.bodyMedium?.copyWith(color: muted),
        ),
      );
    }

    Future<void> toggle(ReminderKind k, bool on, {int? minutes}) async {
      final ok = await service.set(k, on: on, minutes: minutes);
      if (!ok && context.mounted) {
        showMessage(context, '沒有通知權限。請到手機設定允許狐吃顯示通知。');
      }
    }

    return SectionCard(
      title: '提醒',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final k in ReminderKind.values)
            Row(
              children: [
                Expanded(
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(k.label),
                    value: r.isOn(k),
                    onChanged: (v) => toggle(k, v),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    final m = r.minutesOf(k);
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
                      helpText: '${k.label}提醒時間',
                    );
                    if (picked != null) {
                      await toggle(k, true, minutes: picked.hour * 60 + picked.minute);
                    }
                  },
                  child: Text(Reminders.format(r.minutesOf(k))),
                ),
              ],
            ),
          Text(
            '每天在設定的時間提醒你記錄。手機省電時可能晚幾分鐘才跳出；重開機後會自動恢復。',
            style: t.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}
