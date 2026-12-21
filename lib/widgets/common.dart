import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/theme.dart';
import '../core/services/calculations.dart';
import '../core/services/validation.dart';
import 'fox_mascot.dart';

/// Width at which the app switches from phone layout to desktop layout.
const kWideBreakpoint = 840.0;

bool isWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kWideBreakpoint;

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String action = '確定',
  bool destructive = false,
}) async {
  final scheme = Theme.of(context).colorScheme;
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(message)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: scheme.error,
                      foregroundColor: scheme.onError,
                    )
                  : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
}

/// Opens a form: full-screen page on phones, centred dialog on desktop.
Future<T?> openForm<T>(BuildContext context, Widget form) {
  if (!isWide(context)) {
    return Navigator.of(context).push<T>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => form),
    );
  }
  return showDialog<T>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 780),
        child: form,
      ),
    ),
  );
}

/// Numeric text field: decimal keyboard, "next" action, inline validation.
class NumberField extends StatelessWidget {
  const NumberField({
    super.key,
    required this.controller,
    required this.label,
    this.suffix,
    this.validator,
    this.onChanged,
    this.focusNode,
    this.last = false,
    this.onSubmitted,
    this.helper,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String label;
  final String? suffix;
  final String? helper;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final FocusNode? focusNode;
  final bool last;
  final bool autofocus;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    focusNode: focusNode,
    autofocus: autofocus,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [
      FilteringTextInputFormatter.allow(RegExp(r'[0-9０-９.,．]')),
      LengthLimitingTextInputFormatter(12),
    ],
    textInputAction: last ? TextInputAction.done : TextInputAction.next,
    autovalidateMode: AutovalidateMode.onUserInteraction,
    validator: validator,
    onChanged: onChanged,
    onFieldSubmitted: (_) => onSubmitted?.call(),
    decoration: InputDecoration(
      labelText: label,
      suffixText: suffix,
      helperText: helper,
      errorMaxLines: 2,
    ),
  );
}

class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    this.title,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title!,
                        style: t.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

/// Children in equal columns, so edges and numbers line up between rows.
class EvenGrid extends StatelessWidget {
  /// Cards: two columns, four when wide. Cards in a row share one height and
  /// a leftover card takes the rest of its row.
  const EvenGrid.cards({super.key, required this.children}) : _cards = true;

  /// Plain figures inside a card: two columns, four when wide, one when large
  /// text needs the room.
  const EvenGrid.figures({super.key, required this.children}) : _cards = false;

  final List<Widget> children;
  final bool _cards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final em = MediaQuery.textScalerOf(context).scale(12);
      final columns = _cards
          ? (box.maxWidth >= 720 ? 4 : 2)
          : switch (box.maxWidth / em) {
              >= 56 => 4,
              >= 22 => 2,
              _ => 1,
            };
      final cell = (box.maxWidth - 12 * (columns - 1)) / columns;
      final rows = [
        for (var i = 0; i < children.length; i += columns)
          children.sublist(i, math.min(i + columns, children.length)),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) SizedBox(height: _cards ? 12 : 10),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: _cards ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
                children: [
                  for (final (j, child) in row.indexed) ...[
                    if (j > 0) const SizedBox(width: 12),
                    if (_cards && j == row.length - 1)
                      Expanded(child: child)
                    else
                      SizedBox(width: cell, child: child),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// Small labelled figure, e.g. "今日體重 70.5 kg".
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.unit = '',
    this.caption,
    this.color,
    this.icon,
  });

  final String label;
  final String value;
  final String unit;
  final String? caption;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final color = this.color == null ? null : AppColors.text(context, this.color!);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: color ?? muted),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.labelLarge?.copyWith(color: muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  text: value,
                  style: t.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  children: [
                    if (unit.isNotEmpty)
                      TextSpan(
                        text: ' $unit',
                        style: t.textTheme.bodyMedium?.copyWith(color: muted),
                      ),
                  ],
                ),
              ),
            ),
            if (caption != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  caption!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Circular completion ring; turns to the error colour past 100%.
class RingProgress extends StatelessWidget {
  const RingProgress({
    super.key,
    required this.progress,
    required this.color,
    required this.child,
    this.size = 168,
    this.stroke = 14,
  });

  final GoalProgress progress;
  final Color color;
  final Widget child;
  final double size;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(
          ratio: progress.ratio ?? 0,
          color: progress.isOver ? scheme.error : color,
          track: scheme.surfaceContainerHighest,
          stroke: stroke,
        ),
        child: Center(child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.ratio,
    required this.color,
    required this.track,
    required this.stroke,
  });

  final double ratio;
  final Color color;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint);
    if (ratio <= 0) return;
    paint.color = color;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * ratio.clamp(0.0, 1.0),
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.ratio != ratio || old.color != color || old.track != track;
}

/// One nutrient against its goal: bar, completion % and remaining / over.
class GoalBar extends StatelessWidget {
  const GoalBar({
    super.key,
    required this.label,
    required this.progress,
    required this.color,
    this.unit = 'g',
  });

  final String label;
  final GoalProgress progress;
  final Color color;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    final ratio = progress.ratio;
    final status = ratio == null
        ? '未設定目標'
        : progress.isOver
        ? '超出 ${fmt(progress.over)} $unit'
        : '剩餘 ${fmt(progress.remaining)} $unit';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            Text(label, style: t.textTheme.labelLarge),
            const Spacer(),
            Text.rich(
              TextSpan(
                text: fmt(progress.actual),
                style: t.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                children: [
                  TextSpan(
                    text: ' / ${fmt(progress.goal)} $unit',
                    style: t.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: (ratio ?? 0).clamp(0.0, 1.0),
            minHeight: 8,
            color: progress.isOver ? t.colorScheme.error : color,
            backgroundColor: t.colorScheme.surfaceContainerHighest,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(
              ratio == null ? '' : '完成 ${fmt(ratio * 100, digits: 0)}%',
              style: t.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const Spacer(),
            Text(
              status,
              style: t.textTheme.bodySmall?.copyWith(
                color: progress.isOver ? t.colorScheme.error : muted,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class EmptyHint extends StatelessWidget {
  const EmptyHint({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                const PersonaAvatar(size: 64, mood: FoxMood.gentle),
                Positioned(
                  right: -6,
                  bottom: 0,
                  child: Icon(icon, size: 22, color: muted.withValues(alpha: 0.7)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: muted)),
          ],
        ),
      ),
    );
  }
}

/// Page body with a readable maximum width on large screens.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.maxWidth = 1100});
  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ListView(
          padding: EdgeInsets.fromLTRB(wide ? 24 : 12, 8, wide ? 24 : 12, 24),
          children: children,
        ),
      ),
    );
  }
}

const gap = SizedBox(height: 12, width: 12);
