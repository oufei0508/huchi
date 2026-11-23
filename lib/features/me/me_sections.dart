import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/body_profile.dart';
import '../../core/services/day_boundary.dart';
import '../../core/services/energy.dart';
import '../../core/services/goal_linker.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import '../../widgets/fox_mascot.dart';
import '../body_metrics/body_page.dart';
import '../cloud/cloud_sync.dart';
import '../cloud/google_auth.dart';
import 'persona_page.dart';

/// Top of the 「我的」 tab: account / sync status, weight goal, body details
/// and energy estimates. Every value can be tapped to edit.
class MeSections extends StatelessWidget {
  const MeSections({super.key, this.onOpenCloud});

  /// Scrolls to the Google Drive section further down the page.
  final VoidCallback? onOpenCloud;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final today = state.today;
    final body = state.settings.body;
    final height = state.profile.heightCm;
    final weight = state.body.latestWeight?.value;
    final age = EnergyCalc.age(body.birthYear, today);
    final bmr = EnergyCalc.bmr(sex: body.sex, age: age, heightCm: height, weightKg: weight);
    final tdee = EnergyCalc.tdee(bmr, body.activity);
    final plan = EnergyCalc.plan(
      currentKg: weight,
      targetKg: body.targetWeightKg,
      targetDate: body.targetDate,
      today: today,
      tdee: tdee,
      bmr: bmr,
    );
    final bmi = state.body.bmi;

    Future<void> saveBody(BodyProfile next) =>
        state.saveSettings(state.settings.copyWith(body: next));

    Widget grid(List<Widget> tiles) => LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 720 ? 4 : 2;
        final w = (c.maxWidth - 12 * (cols - 1)) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final t in tiles) SizedBox(width: w, child: t)],
        );
      },
    );

    final missing = [
      if (body.sex == Sex.unset) '性別',
      if (age == null) '出生年',
      if (height == null) '身高',
      if (weight == null) '體重',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AccountCard(onTap: onOpenCloud),
        gap,
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            leading: const PersonaAvatar(size: 44, mood: FoxMood.happy),
            title: Text('AI 人設：${state.settings.persona.name}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(
              '${state.settings.persona.style.label} · 叫你「${state.settings.persona.userCall}」'
              '${state.settings.persona.diet.isEmpty && state.settings.persona.dietNotes.isEmpty ? '' : ' · 有飲食限制'}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const PersonaPage()),
            ),
          ),
        ),
        gap,
        _Heading('目標'),
        grid([
          _Tile(
            label: '目標體重',
            value: body.targetWeightKg == null ? '未設定' : '${fmt(body.targetWeightKg)} kg',
            onTap: () async {
              final v = await _askNumber(
                context,
                title: '目標體重',
                unit: 'kg',
                initial: body.targetWeightKg,
                validator: (s) => Validation.weight(s, required: false),
              );
              if (v != null) await saveBody(body.copyWith(targetWeightKg: () => v.value));
            },
          ),
          _Tile(
            label: '目標日期',
            value: body.targetDate == null
                ? '未設定'
                : '${body.targetDate!.year}/${body.targetDate!.month}/${body.targetDate!.day}',
            onTap: () async {
              final now = DateTime(today.year, today.month, today.day);
              final initial = body.targetDate == null
                  ? now.add(const Duration(days: 90))
                  : DateTime(body.targetDate!.year, body.targetDate!.month, body.targetDate!.day);
              final d = await showDatePicker(
                context: context,
                initialDate: initial.isBefore(now) ? now : initial,
                firstDate: now,
                lastDate: now.add(const Duration(days: 365 * 5)),
                helpText: '選擇目標日期',
              );
              if (d != null) {
                await saveBody(body.copyWith(targetDate: () => LogDay(d.year, d.month, d.day)));
              }
            },
          ),
        ]),
        gap,
        _Heading('身體資訊'),
        grid([
          _Tile(
            label: '身高',
            value: height == null ? '未設定' : '${fmt(height)} cm',
            onTap: () async {
              final v = await _askNumber(
                context,
                title: '身高',
                unit: 'cm',
                initial: height,
                validator: Validation.height,
              );
              if (v != null) {
                await state.saveProfile(name: state.profile.displayName, heightCm: v.value);
              }
            },
          ),
          _Tile(
            label: '體重',
            value: weight == null ? '未記錄' : '${fmt(weight)} kg',
            caption: '點一下新增一筆',
            onTap: () => openAddBody(context),
          ),
          _Tile(
            label: '年齡',
            value: age == null ? '未設定' : '$age 歲',
            caption: body.birthYear == null ? null : '${body.birthYear} 年生',
            onTap: () async {
              final v = await _askNumber(
                context,
                title: '出生年（西元）',
                unit: '年',
                initial: body.birthYear?.toDouble(),
                digits: 0,
                validator: (s) {
                  final y = int.tryParse(s?.trim() ?? '');
                  if (s == null || s.trim().isEmpty) return null;
                  return y == null || y < 1900 || y > today.year ? '請輸入 1900–${today.year} 的年份' : null;
                },
              );
              if (v != null) await saveBody(body.copyWith(birthYear: () => v.value?.round()));
            },
          ),
          _Tile(
            label: '性別',
            value: body.sex.label,
            caption: '用於估算基礎代謝',
            onTap: () async {
              final s = await _choose<Sex>(context, '性別', {
                for (final s in Sex.values) s: s.label,
              }, body.sex);
              if (s != null) await saveBody(body.copyWith(sex: s));
            },
          ),
          _Tile(
            label: '活動量',
            value: body.activity.label,
            caption: body.activity.hint,
            onTap: () async {
              final a = await _choose<ActivityLevel>(context, '平常的活動量', {
                for (final a in ActivityLevel.values) a: '${a.label}：${a.hint}',
              }, body.activity);
              if (a != null) await saveBody(body.copyWith(activity: a));
            },
          ),
        ]),
        gap,
        _Heading('指標·能量'),
        if (missing.isNotEmpty) ...[
          FoxSays(
            mood: FoxMood.gentle,
            size: 60,
            text: state.settings.persona.fill('填好${missing.join('、')}，{self}就幫你算每天大概要吃多少～'),
          ),
          gap,
        ],
        grid([
          _Tile(
            label: 'BMI',
            value: bmi == null ? '—' : fmt(bmi),
            caption: bmi == null ? '需要身高與體重' : '健康署分級：${_bmiBand(bmi)}',
          ),
          _Tile(
            label: '基礎代謝',
            value: bmr == null ? '—' : '${bmr.round()} kcal',
            caption: '躺著不動一天消耗的熱量',
          ),
          _Tile(
            label: '每日消耗',
            value: tdee == null ? '—' : '${tdee.round()} kcal',
            caption: '依活動量「${body.activity.label}」估算',
          ),
        ]),
        if (plan != null) ...[gap, _PlanCard(plan: plan)],
        const SizedBox(height: 4),
        Text(
          '基礎代謝用 Mifflin–St Jeor 公式估算，每日消耗是基礎代謝乘上活動係數，都只是估計值。'
          '有疾病、懷孕或特殊需求時，請以醫師或營養師的建議為準。',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// Taiwan Health Promotion Administration adult BMI bands.
  static String _bmiBand(double bmi) => bmi < 18.5
      ? '體重過輕'
      : bmi < 24
      ? '健康體位'
      : bmi < 27
      ? '過重'
      : '肥胖';
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan});
  final GoalPlan plan;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final t = Theme.of(context);
    final kcal = plan.dailyKcal.roundToDouble();
    final direction = plan.changeKg < 0 ? '減' : '增加';
    return SectionCard(
      title: '目標計畫',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            plan.changeKg.abs() < 0.05
                ? '已經在目標體重附近，照每日消耗吃就能維持。'
                : '${plan.days} 天內$direction ${fmt(plan.changeKg.abs())} kg，'
                      '平均每週 ${fmt(plan.weeklyKg.abs(), digits: 2)} kg。',
          ),
          const SizedBox(height: 4),
          Text(
            '建議每日攝取約 ${kcal.round()} kcal',
            style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (plan.warning != null) ...[
            const SizedBox(height: 6),
            Text(plan.warning!, style: TextStyle(color: t.colorScheme.error)),
          ],
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: plan.warning != null
                ? null
                : () async {
                    final ok = await confirm(
                      context,
                      title: '套用為每日熱量目標？',
                      message:
                          '每日熱量目標改為 ${kcal.round()} kcal，蛋白質、脂肪、碳水會依目前的比例一起調整。'
                          '之後仍可在下方「每日營養目標」修改。',
                      action: '套用',
                    );
                    if (!ok || !context.mounted) return;
                    final g = state.settings.goals;
                    final f = g.calories > 0 ? kcal / g.calories : 1.0;
                    await state.saveSettings(
                      state.settings.copyWith(
                        goals: MacroGoals(
                          calories: kcal,
                          protein: g.protein * f,
                          fat: g.fat * f,
                          carbs: g.carbs * f,
                        ),
                      ),
                    );
                    if (context.mounted) showMessage(context, '已套用：每日 ${kcal.round()} kcal');
                  },
            icon: const Icon(Icons.flag_outlined),
            label: const Text('套用為每日熱量目標'),
          ),
        ],
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<GoogleAuth>();
    final sync = context.watch<CloudSync>();
    final t = Theme.of(context);
    final String title, subtitle;
    if (!auth.isSignedIn) {
      title = '登入後可同步資料';
      subtitle = '用 Google 帳號把紀錄自動備份到雲端硬碟';
    } else {
      title = auth.accountEmail!;
      subtitle = sync.syncing
          ? '同步中…'
          : sync.lastError != null
          ? '上次同步失敗：${sync.lastError}'
          : !sync.enabled
          ? '自動同步：關閉'
          : sync.lastSuccess == null
          ? '自動同步：開啟'
          : '自動同步：開啟 · 上次 ${_ago(sync.lastSuccess!)}';
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: const FoxLogo(size: 44),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            color: auth.isSignedIn && sync.lastError != null ? t.colorScheme.error : null,
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }

  static String _ago(DateTime utc) {
    final d = DateTime.now().toUtc().difference(utc);
    if (d.inMinutes < 1) return '剛剛';
    if (d.inHours < 1) return '${d.inMinutes} 分鐘前';
    if (d.inDays < 1) return '${d.inHours} 小時前';
    return '${d.inDays} 天前';
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.value, this.caption, this.onTap});
  final String label;
  final String value;
  final String? caption;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final unset = value == '未設定' || value == '未記錄' || value == '—';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: t.textTheme.bodyMedium?.copyWith(color: muted)),
              const SizedBox(height: 4),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: unset ? muted : null,
                ),
              ),
              if (caption != null)
                Text(
                  caption!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.bodySmall?.copyWith(color: muted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Result of a number dialog: [value] null means "cleared".
class _Entered {
  const _Entered(this.value);
  final double? value;
}

Future<_Entered?> _askNumber(
  BuildContext context, {
  required String title,
  required String unit,
  double? initial,
  int digits = 1,
  String? Function(String?)? validator,
}) {
  final c = TextEditingController(text: initial == null ? '' : fmt(initial, digits: digits));
  final form = GlobalKey<FormState>();
  return showDialog<_Entered>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Form(
        key: form,
        child: TextFormField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: InputDecoration(suffixText: unit, hintText: '留空表示不設定'),
          validator: validator,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            if (!(form.currentState?.validate() ?? false)) return;
            final text = c.text.trim();
            Navigator.pop(ctx, _Entered(text.isEmpty ? null : double.tryParse(text)));
          },
          child: const Text('儲存'),
        ),
      ],
    ),
  );
}

Future<T?> _choose<T>(BuildContext context, String title, Map<T, String> options, T current) =>
    showDialog<T>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          for (final e in options.entries)
            ListTile(
              leading: Icon(e.key == current ? Icons.radio_button_checked : Icons.radio_button_unchecked),
              title: Text(e.value),
              onTap: () => Navigator.pop(ctx, e.key),
            ),
        ],
      ),
    );
