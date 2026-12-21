import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/app/theme.dart';
import 'package:shiji/widgets/common.dart';

void main() {
  for (final b in Brightness.values) {
    test('${b.name}: coloured text, buttons and the selected tab are readable', () {
      final theme = buildTheme(b);
      final s = theme.colorScheme;
      final card = theme.cardTheme.color!;
      for (final c in const [
        AppColors.calories, AppColors.protein, AppColors.fat, AppColors.carbs, AppColors.weight, AppColors.bodyFat,
      ]) {
        expect(AppColors.contrast(AppColors.readable(c, b), card), greaterThanOrEqualTo(4.5), reason: '$c');
      }
      final bar = theme.navigationBarTheme;
      final icon = bar.iconTheme!.resolve({WidgetState.selected})!.color!;
      expect(AppColors.contrast(icon, bar.indicatorColor!), greaterThanOrEqualTo(4.5));
      expect(theme.navigationRailTheme.selectedIconTheme!.color, icon);
      expect(AppColors.contrast(s.onSecondaryContainer, s.secondaryContainer), greaterThanOrEqualTo(6));
      expect(
        AppColors.contrast(s.onPrimaryContainer, s.primaryContainer),
        greaterThanOrEqualTo(4.5),
        reason: 'own messages in the chat',
      );
    });
  }

  testWidgets('cards in a row share a height; a leftover card fills its row', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 340,
          child: EvenGrid.cards(children: [
            for (final (i, text) in ['短', '這一格的文字比較長所以會換成好幾行' * 2, '最後一格'].indexed)
              Card(key: ValueKey(i), margin: EdgeInsets.zero, child: Text(text)),
          ]),
        ),
      ),
    ));
    Size size(int i) => tester.getSize(find.byKey(ValueKey(i)));
    expect(size(0).height, size(1).height);
    expect((size(0).width, size(1).width, size(2).width), (164, 164, 340));
  });
}
