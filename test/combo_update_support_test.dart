import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shiji/app/app_info.dart';
import 'package:shiji/core/models/meal_combo.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/services/backup_service.dart';
import 'package:shiji/core/services/update_check.dart';
import 'package:shiji/features/ai/chat_record_page.dart';
import 'package:shiji/features/me/support_card.dart';

import 'support/helpers.dart';

const _egg = ComboItem(
  name: '蛋餅',
  amount: 1,
  unit: '份',
  nutrition: Nutrition(calories: 330.5, protein: 15, fat: 14, carbs: 33, sodium: 700),
);
const _soy = ComboItem(
  name: '豆漿',
  amount: 400,
  unit: 'ml',
  nutrition: Nutrition(calories: 132, protein: 13.6, fat: 7.2, carbs: 4.4),
);

void main() {
  final now = DateTime.utc(2026, 12, 22, 0, 30); // 08:30 Taipei

  test('combos: same name replaces, use adds entries in order and moves it first', () async {
    var t = now;
    final s = await openState(now: () => t);
    await s.saveCombo('早餐', const [_egg]);
    t = t.add(const Duration(minutes: 1));
    await s.saveCombo('下午茶', const [_soy]);
    t = t.add(const Duration(minutes: 1));
    await s.saveCombo(' 早餐 ', const [_egg, _soy]);
    expect(s.combos.map((c) => c.name), ['早餐', '下午茶']);
    expect(s.combos.first.items, hasLength(2));
    expect(s.combos.first.total.calories, 462.5);

    t = t.add(const Duration(minutes: 1));
    final yesterday = s.today.addDays(-1);
    expect(await s.useCombo(s.combos.last, day: yesterday, meal: MealType.snack), 1);
    expect(s.combos.first.name, '下午茶', reason: 'last used comes first');
    await s.useCombo(s.comboNamed('早餐')!, day: s.today, meal: MealType.breakfast);
    final today = s.entriesOn(s.today);
    expect(today.map((e) => e.name), ['蛋餅', '豆漿']);
    expect(today.first.nutrition.sodium, 700);
    expect(today.last.nutrition.sodium, isNull, reason: 'unknown stays unknown');
    expect(s.entriesOn(yesterday).single.meal, MealType.snack);
  });

  test('damaged combo rows are rejected', () async {
    final s = await openState(now: () => now);
    await s.saveCombo('早餐', const [_egg]);
    final row = s.combos.single.toRow();
    expect(MealCombo.fromRow(row).items.single.nutrition.calories, 330.5);
    for (final bad in ['{oops', '[]', '{}', '[{"name":""}]', '[{"name":"蛋","amount":-1}]', '[3]']) {
      expect(() => MealCombo.fromRow({...row, 'items_json': bad}), throwsFormatException, reason: bad);
    }
  });

  test('combos are in the backup; a backup from before still restores', () async {
    final a = await openState(now: () => now);
    await a.saveCombo('早餐', const [_egg, _soy]);
    final bytes = await a.backup.exportBytes();
    final bundle = BackupService.parse(bytes);
    expect(bundle.summary, contains('常吃組合 1 筆'));
    final b = await openState(now: () => now);
    await b.restoreBackup(bundle);
    expect(b.combos.single.items.last.name, '豆漿');

    final old = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    (old['tables'] as Map).remove(Tables.mealCombos);
    old['schemaVersion'] = 4;
    expect(BackupService.parse(utf8.encode(jsonEncode(old))).counts[Tables.mealCombos], 0);
  });

  group('version check', () {
    Future<UpdateCheck> make(http.Response Function() answer) async => UpdateCheck(
      state: await openState(now: () => now),
      client: MockClient((_) async => answer()),
      current: '1.16.0',
    );
    http.Response tag(Object? t) => http.Response(jsonEncode({'tag_name': t}), 200);

    test('compares numbers, not text', () async {
      expect(await (await make(() => tag('v1.16.0'))).check(), isFalse);
      expect(await (await make(() => tag('v1.9.9'))).check(), isFalse);
      final u = await make(() => tag('v1.100.0'));
      expect(await u.check(), isTrue);
      expect(u.announce, '1.100.0');
      await u.skip();
      expect(u.announce, isNull);
      expect(u.newer, '1.100.0');
    });

    test('odd answers and failures are "unknown", never an announcement', () async {
      for (final answer in <http.Response Function()>[
        () => tag('v2.0.0-beta'),
        () => tag(null),
        () => http.Response('[]', 200),
        () => http.Response('<html>', 200),
        () => http.Response('{}', 403),
        () => throw http.ClientException('offline'),
      ]) {
        final u = await make(answer);
        expect(await u.check(), isNull);
        expect(u.announce, isNull);
        expect(u.checking, isFalse);
      }
    });

    test('switched off: start asks nothing', () async {
      var asked = 0;
      final state = await openState(now: () => now);
      await state.saveSettings(state.settings.copyWith(checkUpdates: false));
      await UpdateCheck(
        state: state,
        client: MockClient((_) async {
          asked++;
          return tag('v9.0.0');
        }),
      ).start();
      expect(asked, 0);
    });
  });

  test('a long answer is cut before it is sent for listing', () {
    final d = ChatRecordPage.description('問', '雞' * 5000);
    expect(d.length, lessThan(3300));
    expect(d, contains('…（略）'));
  });

  testWidgets('support card: hidden without a page, opens exactly that page', (tester) async {
    expect(AppInfo.sponsorUrl.isEmpty || SupportCard.link(AppInfo.sponsorUrl) != null, isTrue);
    for (final bad in ['', 'http://example.com/me', 'javascript:alert(1)', 'https://', 'huchi://x']) {
      expect(SupportCard.link(bad), isNull, reason: bad);
    }
    final opened = <Uri>[];
    final state = (await tester.runAsync(() => openState(now: () => now)))!;
    Widget page(String url) => ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        home: Scaffold(
          body: SupportCard(
            url: url,
            open: (u) async {
              opened.add(u);
              return false;
            },
          ),
        ),
      ),
    );
    await tester.pumpWidget(page(''));
    expect(find.text('請我喝杯咖啡'), findsNothing);
    await tester.pumpWidget(page('https://example.com/huchi'));
    expect(find.textContaining('example.com'), findsOneWidget, reason: 'says where it goes');
    await tester.tap(find.text('請我喝杯咖啡'));
    await tester.pump();
    expect(opened, [Uri.parse('https://example.com/huchi')]);
    expect(find.textContaining('無法開啟瀏覽器'), findsOneWidget);
    // Let the message leave before the test ends.
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
