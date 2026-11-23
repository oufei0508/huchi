import 'package:flutter/painting.dart';

/// Light clean-up of model replies for plain chat bubbles. Models often
/// answer in Markdown even when asked not to; the bubble shows **bold** as
/// bold and drops the other markup instead of printing the symbols.
abstract final class ChatText {
  static final _heading = RegExp(r'^\s{0,3}#{1,6}\s+');
  static final _bullet = RegExp(r'^(\s*)[-*+]\s+');
  static final _rule = RegExp(r'^\s*([-*_])(\s*\1){2,}\s*$');

  /// One line with list / heading markers normalised; [bold] is set when the
  /// line was a heading.
  static ({String text, bool heading}) _line(String raw) {
    if (_rule.hasMatch(raw)) return (text: '', heading: false);
    if (_heading.hasMatch(raw)) return (text: raw.replaceFirst(_heading, ''), heading: true);
    final b = _bullet.firstMatch(raw);
    if (b != null) return (text: '${b.group(1)}・${raw.substring(b.end)}', heading: false);
    return (text: raw, heading: false);
  }

  /// Plain text without any markup (used when the reply is copied elsewhere).
  static String plain(String text) => [
    for (final l in text.split('\n')) _line(l).text.replaceAll('**', '').replaceAll('__', '').replaceAll('`', ''),
  ].join('\n');

  /// Spans for display: **…** becomes bold, headings bold, markers removed.
  static TextSpan spans(String text, TextStyle? base) {
    final bold = (base ?? const TextStyle()).copyWith(fontWeight: FontWeight.w700);
    final out = <InlineSpan>[];
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final l = _line(lines[i]);
      final parts = l.text.replaceAll('`', '').split('**');
      for (var j = 0; j < parts.length; j++) {
        if (parts[j].isEmpty) continue;
        // Odd segments sat between ** pairs. An unmatched trailing ** (odd
        // number of markers) just disappears.
        final strong = l.heading || (j.isOdd && j < parts.length - (parts.length.isEven ? 1 : 0));
        out.add(TextSpan(text: parts[j], style: strong ? bold : null));
      }
      if (i < lines.length - 1) out.add(const TextSpan(text: '\n'));
    }
    return TextSpan(style: base, children: out);
  }
}
