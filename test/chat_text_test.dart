import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/features/ai/ai_provider.dart';
import 'package:shiji/features/ai/chat_text.dart';

String _visible(TextSpan s) => s.toPlainText();

List<String> _bold(TextSpan s) => [
  for (final c in s.children!.cast<TextSpan>())
    if (c.style?.fontWeight == FontWeight.w700) c.text!,
];

void main() {
  // Shaped like a real reply seen on the phone.
  const reply = '老大，**這組設定可以當減脂的起點**。\n'
      '\n'
      '- 蛋白質 **120 g**：480 kcal\n'
      '* 脂肪 60 g\n'
      '## 今天\n'
      '---\n'
      '回到今天，**還剩 1,078 kcal**。';

  test('bold markers become bold text; no symbols are shown', () {
    final s = ChatText.spans(reply, const TextStyle(fontSize: 14));
    final text = _visible(s);
    expect(text, isNot(contains('**')));
    expect(text, isNot(contains('##')));
    expect(text, contains('・蛋白質 120 g：480 kcal'));
    expect(text, contains('・脂肪 60 g'));
    expect(_bold(s), containsAll(['這組設定可以當減脂的起點', '120 g', '還剩 1,078 kcal', '今天']));
    expect(_bold(s), isNot(contains('：480 kcal')));
  });

  test('an unmatched marker just disappears', () {
    final s = ChatText.spans('約 250 kcal** 合計', null);
    expect(_visible(s), '約 250 kcal 合計');
  });

  test('plain text for analysis has no markup', () {
    final p = ChatText.plain(reply);
    expect(p, isNot(contains('*')));
    expect(p, isNot(contains('#')));
    expect(p, contains('・蛋白質 120 g：480 kcal'));
  });

  test('long chats are trimmed; the latest question is always whole', () {
    final long = '滷' * 2000;
    final turns = [
      for (var i = 0; i < 20; i++) ChatTurn(fromUser: i.isEven, text: 'Q$i $long'),
      ChatTurn(fromUser: true, text: '最後 $long'),
    ];
    final prompt = AiPrompts.chatPrompt(today: 'x', turns: turns);
    final convo = prompt.substring(prompt.indexOf('【對話】'));
    expect(convo, contains('最後 $long'));
    expect(convo, contains('（更早的對話已省略）'));
    expect(convo, isNot(contains('Q0 ')));
    expect(convo.length, lessThan(AiPrompts.chatHistoryChars + long.length + 200));
    // Short chats are sent unchanged.
    final short = AiPrompts.chatPrompt(today: 'x', turns: const [
      ChatTurn(fromUser: true, text: '鹹水雞多少卡'),
      ChatTurn(fromUser: false, text: '約 300 kcal'),
      ChatTurn(fromUser: true, text: '加玉米筍呢'),
    ]);
    expect(short, isNot(contains('省略')));
    expect(short.indexOf('鹹水雞多少卡'), lessThan(short.indexOf('加玉米筍呢')));
  });

  test('the chat instructions ask for plain text', () {
    final prompt = AiPrompts.chatPrompt(today: 'x', turns: const []);
    expect(prompt, contains('不要用 Markdown'));
    expect(prompt, contains('「・」開頭'));
  });
}
