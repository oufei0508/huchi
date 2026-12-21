import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiji/core/services/barcode_lookup.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:shiji/app/app.dart';
import 'package:shiji/app/app_info.dart';
import 'package:shiji/app/app_state.dart';
import 'package:shiji/core/models/ai_persona.dart';
import 'package:shiji/core/models/app_settings.dart';
import 'package:shiji/core/models/body_profile.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/models/workout.dart';
import 'package:shiji/core/services/file_io.dart';
import 'package:shiji/core/services/secret_store.dart';
import 'package:shiji/features/ai/ai_provider.dart';
import 'package:shiji/features/analytics/analytics_page.dart';
import 'package:shiji/features/ai/chat_page.dart';
import 'package:shiji/features/ai/claude/claude_provider.dart';
import 'package:shiji/features/auth/chatgpt_auth.dart';
import 'package:shiji/features/cloud/drive_backup_repository.dart';
import 'package:shiji/features/cloud/google_auth.dart';

import 'support/claude_fakes.dart';
import 'support/helpers.dart';

class FakeAi implements AiProvider {
  int calls = 0;

  /// Prompts sent to the chat, and the reply it streams back.
  final List<String> chatPrompts = [];
  String chatReply = '鹹水雞雞腿一份約 250 kcal、蛋白質 25 g；花椰菜約 30 kcal。合計約 280 kcal。';

  @override
  Future<String> chat({
    required String model,
    required String prompt,
    List<AiImage> images = const [],
    void Function(String soFar)? onText,
  }) async {
    chatPrompts.add(prompt);
    onText?.call(chatReply.substring(0, 10));
    onText?.call(chatReply);
    return chatReply;
  }

  /// Number of photos in each food request.
  final List<int> photoCounts = [];
  final List<String> foodDescriptions = [];
  String? foodError;
  String? noFood;

  @override
  String get id => AiProviderKind.chatgpt.providerId;

  @override
  String? get lastModelUsed => null;

  @override
  Future<List<AiModel>> listModels() async => const [AiModel('m1', 'Model 1')];

  @override
  Future<FoodAnalysisResult> analyzeFood({
    required String model,
    String? description,
    List<AiImage> images = const [],
  }) async {
    calls++;
    photoCounts.add(images.length);
    foodDescriptions.add(description ?? '');
    if (foodError != null) throw AiException(foodError!);
    if (noFood != null) throw NoFoodFound(noFood!);
    return FoodAnalysisResult(
      [
        FoodEstimate(
          name: '雞腿便當',
          amount: 1,
          unit: '份',
          calories: 820,
          protein: 35,
          fat: 30,
          carbs: 98,
        ),
      ],
      '依常見份量估算',
      '',
    );
  }

  @override
  Future<BodyReportReading> readBodyReport({
    required String model,
    required AiImage image,
  }) async => BodyReportReading(weightKg: 70, bodyFatPct: 20);

  @override
  Future<String> summarizeTrend({required String model, required String data}) async =>
      '摘要';
}

class FakeFileIo implements FileIo {
  final Map<String, Uint8List> saved = {};
  PickedFile? nextJson;

  @override
  Future<bool> save(String fileName, Uint8List bytes, String mimeType) async {
    saved[fileName] = bytes;
    return true;
  }

  @override
  Future<PickedFile?> pickJson() async => nextJson;

  /// Phone behaviour (camera available) when true.
  bool camera = false;
  PickedFile? nextPhoto;
  PickedFile? lostPhoto;
  final List<bool> photoRequests = [];

  @override
  bool get canTakePhoto => camera;

  @override
  Future<PickedFile?> pickPhoto({bool camera = false}) async {
    photoRequests.add(camera);
    return nextPhoto;
  }

  /// What the gallery returns next, and the limits it was asked for.
  List<PickedFile> nextGallery = [];
  final List<int> galleryLimits = [];

  @override
  Future<List<PickedFile>> pickPhotos({required int limit}) async {
    galleryLimits.add(limit);
    return nextGallery.take(limit).toList();
  }

  @override
  Future<PickedFile?> recoverLostPhoto() async {
    final p = lostPhoto;
    lostPhoto = null;
    return p;
  }
}

class FakeCloud implements CloudBackupRepository {
  @override
  Future<List<CloudBackupInfo>> list() async => const [];
  @override
  Future<CloudBackupInfo> upload(Uint8List bytes, {required String device}) =>
      throw UnimplementedError();
  @override
  Future<Uint8List> download(CloudBackupInfo info) => throw UnimplementedError();
  @override
  Future<void> delete(CloudBackupInfo info) async {}
}

class Harness {
  late AppState state;
  late AppDependencies deps;
  final ai = FakeAi();

  /// Scripted Claude Code executable behind the real Claude provider.
  final claudeFake = FakeClaude();
  late ClaudeConnection claude;
  final files = FakeFileIo();
  final List<String> barcodeRequests = [];

  /// Version GitHub reports, and what the app sent to ask.
  String latestTag = 'v${AppInfo.version}';
  final List<http.BaseRequest> updateRequests = [];
  final recovery = MemoryRecoveryStore();
  final now = DateTime.utc(2026, 10, 6, 4); // 12:00 Asia/Taipei

  /// Real SQLite (in memory) + fakes for everything that needs a network.
  Future<void> start(
    WidgetTester tester, {
    required Size size,
    bool signedIn = false,
    ClaudePlatformSupport claudeSupport = const ClaudePlatformSupport.supported(),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      state = await openState(now: () => now, recovery: recovery);
      final secrets = MemorySecretStore();
      if (signedIn) {
        await secrets.write(
          'chatgpt.session',
          jsonEncode({
            'clientId': 'oaiapp_test',
            'subject': 'u1',
            'email': 'me@example.com',
            'idToken': 'x.y.z',
            'accessToken': 'unused-by-fake-provider',
            'refreshToken': null,
            'scope': ChatGptAuth.scopes,
            'expiresAt': '2099-01-01T00:00:00.000Z',
          }),
        );
        await state.saveSettings(
          state.settings.copyWith(aiModel: 'm1', aiModelLabel: 'Model 1'),
        );
      }
      final auth = ChatGptAuth(
        secrets: secrets,
        launchBrowser: (_) async => fail('tests must not open a browser'),
      );
      await auth.restore();
      final google = DesktopGoogleAuth(
        secrets,
        launchBrowser: (_) async => fail('tests must not open a browser'),
      );
      await google.restore();
      final work = await Directory.systemTemp.createTemp('shiji_widget_claude_');
      addTearDown(() => work.deleteSync(recursive: true));
      claude = ClaudeConnection(
        secrets: secrets,
        workDirectory: work.path,
        support: claudeSupport,
        environment: const {'USERPROFILE': r'C:\Users\me'},
        runner: claudeFake.run,
        fileExists: (_) => true,
        terminal: (_, _, _) async => fail('tests must not open a terminal'),
      );
      deps = AppDependencies(
        state: state,
        recovery: recovery,
        chatGptAuth: auth,
        claude: claude,
        aiHub: AiHub({
          AiProviderKind.chatgpt: ai,
          AiProviderKind.claude: ClaudeSubscriptionProvider(claude),
        }),
        googleAuth: google,
        cloud: FakeCloud(),
        fileIo: files,
        updateClient: MockClient((r) async {
          updateRequests.add(r);
          return http.Response(jsonEncode({'tag_name': latestTag}), 200);
        }),
        barcodeLookup: BarcodeLookup(client: MockClient((r) async {
          barcodeRequests.add(r.url.path);
          return r.url.path.contains('4710088410217')
              ? http.Response.bytes(
                  utf8.encode(jsonEncode({
                    'status': 1,
                    'product': {
                      'product_name_zh': '無糖豆漿',
                      'brands': '義美',
                      'quantity': '400 ml',
                      'serving_quantity': 400,
                      'nutriments': {
                        'energy-kcal_100g': 33,
                        'proteins_100g': 3.4,
                        'fat_100g': 1.8,
                        'carbohydrates_100g': 1.1,
                      },
                    },
                  })),
                  200,
                )
              : http.Response('{"status":0}', 404);
        })),
      );
    });
    await tester.pumpWidget(ShijiApp(deps));
    await tester.pumpAndSettle();
  }

  /// Lets real database I/O finish, then rebuilds.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
    }
  }
}

/// Types a description on the AI page and presses the analyse button.
Future<void> analyzeFood(WidgetTester tester, Harness h) async {
  await reveal(tester, find.text('開始分析'));
  await tester.enterText(find.byType(TextField).first, '雞腿便當一個');
  await tester.pump();
  await tester.tap(find.text('開始分析'));
  await h.settle(tester);
}

bool analyzeEnabled(WidgetTester tester) =>
    tester.widget<ButtonStyleButton>(btn('開始分析')).enabled;

/// Chooses an analysis source with the switch on the current page.
Future<void> chooseSource(WidgetTester tester, Harness h, AiProviderKind kind) async {
  await reveal(tester, find.text(kind.label), delta: -200);
  await tester.tap(find.text(kind.label));
  await h.settle(tester);
}

const phone = Size(390, 844);
const desktop = Size(1366, 860);

Finder field(String label) => find.widgetWithText(TextFormField, label);

/// A visible button (any Material button flavour) with this label.
Finder btn(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
);

/// Scrolls the current page until [target] is on screen.
Future<void> reveal(WidgetTester tester, Finder target, {double delta = 200}) async {
  await tester.scrollUntilVisible(
    target,
    delta,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('phone: bottom navigation, key figures and fixed actions', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('趨勢')), findsNothing);
    expect(find.byType(NavigationDestination), findsNWidgets(6));
    for (final label in ['今日體重', '7 日平均體重', '體脂率', '今日攝取', '蛋白質', '脂肪', '碳水']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    for (final action in ['新增飲食', '新增體重']) {
      expect(btn(action), findsOneWidget, reason: action);
    }
    expect(btn('AI 分析'), findsNothing, reason: 'AI is the tab; not repeated in the bar');
  });

  testWidgets('desktop: sidebar navigation instead of bottom bar', (tester) async {
    final h = Harness();
    await h.start(tester, size: desktop);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('分餐合計'), findsOneWidget);
    // Every destination renders without layout errors.
    for (final tab in ['飲食', '體態', '運動', 'AI', '我的', '首頁']) {
      await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text(tab)));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('phone: every tab lays out without overflow, light and dark', (tester) async {
    final h = Harness();
    await h.start(tester, size: const Size(360, 720));
    for (final tab in ['飲食', '體態', '運動', 'AI', '我的', '首頁']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('我的')));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('深色'));
    await tester.tap(find.text('深色'));
    await h.settle(tester);
    expect(Theme.of(tester.element(find.byType(NavigationBar))).brightness, Brightness.dark);
  });

  testWidgets('barcode: typed on desktop, looked up, saved, then found offline next time', (tester) async {
    final h = Harness();
    await h.start(tester, size: desktop);
    await tester.tap(btn('新增飲食'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('掃條碼'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '4710088410217');
    await tester.tap(find.text('查詢'));
    await h.settle(tester);
    expect(find.text('義美 無糖豆漿'), findsOneWidget);
    expect(find.textContaining('Open Food Facts'), findsWidgets);
    await tester.tap(find.text('儲存'));
    await h.settle(tester);
    final e = h.state.entries.single;
    expect(e.amount, 400);
    expect(e.unit, 'ml');
    expect(e.nutrition.calories, closeTo(132, 1e-9));
    expect(h.state.presets.single.barcode, '4710088410217');
    expect(h.barcodeRequests, hasLength(1));

    // Second time: taken from the food library, no network request.
    await tester.tap(btn('新增飲食'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('掃條碼'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '4710088410217');
    await tester.tap(find.text('查詢'));
    await h.settle(tester);
    expect(find.textContaining('你之前存的「義美 無糖豆漿」'), findsWidgets);
    expect(h.barcodeRequests, hasLength(1));
  });

  testWidgets('add weight and food from the phone, dashboard updates', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone);

    await tester.tap(btn('新增體重'));
    await tester.pumpAndSettle();
    await tester.enterText(field('體重'), '70.5');
    await tester.enterText(field('體脂率（量測值）'), '21');
    await tester.tap(find.text('儲存'));
    await h.settle(tester);
    expect(h.state.metrics.single.weightKg, 70.5);
    expect(find.textContaining('70.5 kg'), findsWidgets);

    // Empty body form is blocked by validation.
    await tester.tap(btn('新增體重'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('儲存'));
    await tester.pumpAndSettle();
    expect(find.text('請至少輸入體重或體脂率'), findsWidgets);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(h.state.metrics.length, 1);

    await tester.tap(btn('新增飲食'));
    await tester.pumpAndSettle();
    await tester.enterText(field('食物名稱'), '雞胸肉');
    await tester.enterText(field('份量'), '100');
    await tester.enterText(field('熱量'), '165');
    await tester.enterText(field('蛋白質'), '31');
    await tester.enterText(field('脂肪'), '3.6');
    await tester.enterText(field('碳水'), '0');
    await tester.tap(find.text('儲存'));
    await h.settle(tester);
    expect(h.state.entries.single.nutrition.calories, 165);
    expect(h.state.presets.single.name, '雞胸肉', reason: 'learned into the food library');
    expect(find.text('165'), findsWidgets);

    // Second entry: pick the preset, change the amount → proportional values.
    await tester.tap(btn('新增飲食'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, '雞胸肉'));
    await tester.pumpAndSettle();
    await tester.enterText(field('份量'), '150');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, '247.5'), findsOneWidget);
    await tester.tap(find.text('儲存'));
    await h.settle(tester);
    final second = h.state.entries.last;
    expect(second.amount, 150);
    expect(second.nutrition.calories, closeTo(247.5, 1e-9));
    expect(second.nutrition.protein, closeTo(46.5, 1e-9));
    expect(second.nutrition.fat, closeTo(5.4, 1e-9));
    expect(h.state.presets.single.usageCount, 2);
    expect(h.state.summaryOn(h.state.today).total.calories, closeTo(412.5, 1e-9));
  });

  for (final (name, size) in [('phone', phone), ('desktop', desktop)]) {
    testWidgets('$name: pages render real data (lists, charts) and copy works', (tester) async {
      final h = Harness();
      await h.start(tester, size: size);
      await tester.runAsync(() async {
        final s = h.state;
        await s.saveProfile(name: '小明', heightCm: 175);
        // 25 days of weights (two on some days, gaps on others) + body fat.
        for (var d = 24; d >= 0; d--) {
          if (d % 6 == 5) continue;
          final day = s.today.addDays(-d);
          await s.addMetric(
            measuredAt: s.clock.instantForLogDay(day, 7, 0),
            weightKg: 72 - (24 - d) * 0.08,
            bodyFatPct: d % 3 == 0 ? 22 - (24 - d) * 0.05 : null,
          );
          if (d % 4 == 0) {
            await s.addMetric(
              measuredAt: s.clock.instantForLogDay(day, 21, 30),
              weightKg: 72.6 - (24 - d) * 0.08,
            );
          }
        }
        // Food on 5 of the last 7 days, one of them above the calorie goal.
        for (final d in [6, 5, 3, 2, 1]) {
          final day = s.today.addDays(-d);
          for (final (meal, hour, food, kcal) in [
            (MealType.breakfast, 8, '燕麥牛奶', 380.0),
            (MealType.lunch, 12, '雞腿便當', d == 2 ? 1500.0 : 820.0),
            (MealType.dinner, 19, '鮭魚沙拉', 540.0),
          ]) {
            await s.addEntry(
              s.newEntry(
                day: day,
                meal: meal,
                name: food,
                amount: 1,
                unit: '份',
                nutrition: Nutrition(
                  calories: kcal,
                  protein: kcal * 0.05,
                  fat: kcal * 0.035,
                  carbs: kcal * 0.11,
                ),
                eatenAt: s.clock.instantForLogDay(day, hour, 0),
                note: meal == MealType.dinner ? '少油' : '',
              ),
            );
          }
        }
      });
      await tester.pumpAndSettle();

      Future<void> go(String tab) async {
        final nav = name == 'phone' ? find.byType(NavigationBar) : find.byType(NavigationRail);
        await tester.tap(find.descendant(of: nav, matching: find.text(tab)));
        await tester.pumpAndSettle();
      }

      // Dashboard shows the averages computed from the seeded data.
      expect(find.textContaining('天有量測'), findsWidgets);
      expect(find.textContaining('較前週'), findsWidgets);

      await go('體態');
      expect(find.text('量測紀錄'), findsOneWidget);
      expect(find.textContaining('當日平均'), findsWidgets);
      expect(find.textContaining('健康體位'), findsWidgets);

      // Trends live under 體態 now (second sub-tab).
      await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('趨勢')));
      await tester.pumpAndSettle();
      expect(find.text('體重趨勢'), findsOneWidget);
      expect(find.textContaining('週比較'), findsOneWidget);
      expect(find.textContaining('下降中'), findsOneWidget);
      await tester.tap(find.text('90天'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1年'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('每週平均'),
        200,
        scrollable: find.descendant(of: find.byType(AnalyticsPage), matching: find.byType(Scrollable)).first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('前一週'));
      await tester.pumpAndSettle();
      // Today is Tuesday 10/6: this week has Monday only, last week four days.
      expect(find.text('本週 10/5–10/11'), findsOneWidget);
      expect(find.textContaining('1 天的平均'), findsOneWidget);
      await tester.tap(find.byTooltip('前一週'));
      await tester.pumpAndSettle();
      expect(find.text('上週 9/28–10/4'), findsOneWidget);
      expect(find.textContaining('4 天的平均'), findsOneWidget);
      expect(find.textContaining('無紀錄'), findsWidgets);

      // Food page: today is empty; copy the previous day with a meal override.
      await go('飲食');
      expect(find.textContaining('這一天還沒有飲食紀錄'), findsOneWidget);
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('複製前一天'));
      await tester.pumpAndSettle();
      expect(find.textContaining('共 3 筆，合計 1740 kcal'), findsOneWidget);
      await tester.tap(find.text('複製').last);
      await h.settle(tester);
      expect(h.state.entriesOn(h.state.today).length, 3);
      expect(find.text('雞腿便當'), findsOneWidget);
      // The dinner card can be below the fold on a phone.
      await reveal(tester, find.textContaining('少油'));
      expect(find.textContaining('少油'), findsOneWidget);
      await reveal(tester, find.byType(TextField), delta: -200);

      // Search across all dates and filter by meal.
      await tester.enterText(find.byType(TextField), '便當');
      await tester.pumpAndSettle();
      expect(find.text('雞腿便當'), findsOneWidget);
      expect(find.text('燕麥牛奶'), findsNothing);
      await tester.tap(find.text('搜尋所有日期'));
      await tester.pumpAndSettle();
      expect(find.textContaining('所有日期 · 6 筆'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '晚餐'));
      await tester.pumpAndSettle();
      expect(find.text('沒有符合條件的紀錄'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '全部'));
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();

      // Previous day, then delete one entry through the row menu.
      await tester.tap(find.byTooltip('前一天'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('鮭魚沙拉'));
      expect(find.text('鮭魚沙拉'), findsOneWidget);
      await tester.tap(find.byTooltip('紀錄操作').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('刪除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '刪除'));
      await h.settle(tester);
      expect(h.state.entriesOn(h.state.today.addDays(-1)).length, 2);

      // Food library was learned from the entries.
      await reveal(tester, find.byTooltip('更多'), delta: -200);
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('食品庫'));
      await tester.pumpAndSettle();
      expect(find.textContaining('使用 5 次'), findsNWidgets(3));
    });
  }

  testWidgets('goal fields are linked both ways and saved at full precision', (tester) async {
    final h = Harness();
    await h.start(tester, size: desktop);
    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('我的')));
    await tester.pumpAndSettle();

    String text(String key) => tester
        .widget<TextFormField>(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.byType(TextFormField),
          ),
        )
        .controller!
        .text;
    await reveal(tester, find.byKey(const Key('goal-carbs')));
    expect(text('goal-calories'), '2000');

    await tester.enterText(find.byKey(const Key('goal-protein')), '150');
    await tester.pump();
    expect(text('goal-calories'), '2100'); // 150×4 + 66.67×9 + 225×4
    expect(text('goal-carbs'), '225');

    await tester.enterText(find.byKey(const Key('goal-calories')), '4200');
    await tester.pump();
    expect(text('goal-protein'), '300');
    expect(text('goal-fat'), '133.33');
    expect(text('goal-carbs'), '450');

    // Clearing a field must not disturb the others and blocks saving.
    await tester.enterText(find.byKey(const Key('goal-fat')), '');
    await tester.pump();
    expect(text('goal-protein'), '300');
    await reveal(tester, find.text('儲存設定'));
    await tester.tap(find.text('儲存設定'));
    await h.settle(tester);
    expect(h.state.settings.goals.calories, 2000, reason: 'invalid form not saved');

    await tester.enterText(find.byKey(const Key('goal-fat')), '100');
    await tester.pump();
    expect(text('goal-calories'), '3900'); // 300×4 + 100×9 + 450×4
    await tester.enterText(find.byKey(const Key('goal-calories')), '2000');
    await tester.pump();
    await reveal(tester, find.text('儲存設定'));
    await tester.tap(find.text('儲存設定'));
    await h.settle(tester);

    final g = h.state.settings.goals;
    expect(g.calories, 2000);
    expect(g.protein, closeTo(300 * 2000 / 3900, 1e-9));
    expect(g.protein, isNot(double.parse(g.protein.toStringAsFixed(2))), reason: 'not the rounded text');
    expect(g.macroEnergy, closeTo(2000, 1e-9));

    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('首頁')));
    await tester.pumpAndSettle();
    expect(find.text('/ 2000 kcal'), findsOneWidget);
    expect(find.textContaining('/ 153.8 g'), findsOneWidget, reason: 'protein goal on dashboard');
  });

  testWidgets('AI result is only a draft until the user confirms', (tester) async {
    final h = Harness();
    await h.start(tester, size: desktop, signedIn: true);
    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('AI')));
    await tester.pumpAndSettle();
    expect(find.textContaining('已登入：me@example.com'), findsWidgets);

    Future<void> analyze() => analyzeFood(tester, h);

    await analyze();
    expect(h.ai.calls, 1);
    expect(find.text('分析結果（尚未寫入）'), findsOneWidget);
    expect(h.state.entries, isEmpty, reason: 'nothing written before confirmation');
    expect(h.state.analyses.single.status, AiStatus.draft);

    await tester.ensureVisible(find.text('捨棄'));
    await tester.tap(find.text('捨棄'));
    await h.settle(tester);
    expect(h.state.entries, isEmpty);
    expect(h.state.analyses.single.status, AiStatus.discarded);

    await reveal(tester, find.text('開始分析'), delta: -200);
    await analyze();
    await tester.ensureVisible(find.text('確認寫入'));
    await tester.tap(find.text('確認寫入'));
    await tester.pumpAndSettle();
    expect(h.state.entries, isEmpty, reason: 'second confirmation dialog still pending');
    await tester.tap(find.widgetWithText(FilledButton, '確認寫入').last);
    await h.settle(tester);
    final e = h.state.entries.single;
    expect((e.name, e.nutrition.calories), ('雞腿便當', 820));
    final confirmed = h.state.analyses.where((a) => a.status == AiStatus.confirmed);
    expect(e.aiAnalysisId, confirmed.single.id);
    expect(h.state.analyses.length, 2);
  });

  testWidgets('Claude source: own status, same draft flow, source recorded, GPT untouched', (tester) async {
    final h = Harness()..claudeFake.status = statusJson('claude.ai');
    await h.start(tester, size: desktop, signedIn: true);
    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('AI')));
    await tester.pumpAndSettle();
    expect(find.text('AI 分析來源'), findsOneWidget);
    expect(h.claudeFake.invocations, isEmpty, reason: 'Claude Code is not started while GPT is selected');

    await chooseSource(tester, h, AiProviderKind.claude);
    expect(h.state.settings.aiProvider, AiProviderKind.claude);
    expect(h.state.settings.aiModel, 'm1', reason: 'GPT model choice kept');
    expect(find.textContaining('可以使用'), findsOneWidget);
    expect(find.textContaining('GPT 訂閱：已登入：me@example.com'), findsOneWidget, reason: 'GPT stays signed in');

    await analyzeFood(tester, h);
    expect(h.ai.calls, 0, reason: 'GPT must not be called');
    expect(h.claudeFake.prompts.length, 1);
    expect(find.text('分析結果（尚未寫入）'), findsOneWidget);
    expect(find.text('來源：Claude 訂閱'), findsOneWidget);
    expect(h.state.entries, isEmpty, reason: 'still a draft');
    final record = h.state.analyses.single;
    expect(record.provider, 'claude-subscription');
    expect(record.model, 'claude-opus-5-5', reason: 'the model Claude Code reported');
    expect(record.status, AiStatus.draft);

    await tester.ensureVisible(find.text('確認寫入'));
    await tester.tap(find.text('確認寫入'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '確認寫入').last);
    await h.settle(tester);
    final entry = h.state.entries.single;
    expect(entry.name, '雞腿便當');
    expect(entry.note, 'AI 估算（Claude 訂閱）');
    expect(entry.aiAnalysisId, record.id);

    // Back to GPT: its sign-in and model are as before, and now only GPT is used.
    await chooseSource(tester, h, AiProviderKind.chatgpt);
    expect(find.textContaining('Claude 訂閱：已登入'), findsOneWidget, reason: 'Claude status kept');
    await analyzeFood(tester, h);
    expect(h.ai.calls, 1);
    expect(h.claudeFake.prompts.length, 1);
    final gpt = h.state.analyses.firstWhere((a) => a.status == AiStatus.draft);
    expect((gpt.provider, gpt.model), ('chatgpt-subscription', 'm1'));
    expect(find.text('來源：GPT 訂閱'), findsOneWidget);
  });

  testWidgets('Claude failures are shown and never fall back to GPT', (tester) async {
    final h = Harness();
    await h.start(tester, size: desktop, signedIn: true);
    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('AI')));
    await tester.pumpAndSettle();
    await chooseSource(tester, h, AiProviderKind.claude);

    // Signed out of Claude Code: analysis is unavailable even though GPT is ready.
    expect(find.textContaining('尚未以 Claude 訂閱帳號登入'), findsOneWidget);
    expect(find.text('在終端機登入 Claude Code'), findsOneWidget);
    await reveal(tester, find.text('開始分析'));
    expect(analyzeEnabled(tester), isFalse);

    // Signed in, but the reply is unusable.
    h.claudeFake
      ..status = statusJson('claude.ai')
      ..reply = '抱歉，我無法判斷';
    await reveal(tester, find.text('重新檢查'), delta: -200);
    await tester.tap(find.text('重新檢查'));
    await h.settle(tester);
    expect(analyzeEnabled(tester), isTrue);
    await analyzeFood(tester, h);
    expect(find.textContaining('Claude 訂閱：'), findsWidgets, reason: 'error names the source');
    expect(find.text('分析結果（尚未寫入）'), findsNothing);

    // The login turns out to be an API key at request time: refused before any request.
    final before = h.claudeFake.prompts.length;
    h.claudeFake
      ..status = statusJson('api_key')
      ..reply = defaultFoodReply;
    await analyzeFood(tester, h);
    expect(h.claudeFake.prompts.length, before, reason: 'no claude -p with an API key');
    expect(find.textContaining('另外計費'), findsWidgets);

    expect(h.ai.calls, 0, reason: 'never silently switched to GPT');
    expect(h.state.analyses, isEmpty);
    expect(h.state.entries, isEmpty);
    expect(h.state.settings.aiProvider, AiProviderKind.claude, reason: 'selection unchanged by failures');
  });

  testWidgets('phone: take a photo with the camera and analyse it; lost photo is recovered', (tester) async {
    final h = Harness();
    h.files
      ..camera = true
      ..lostPhoto = PickedFile('lost.jpg', Uint8List(2048))
      ..nextPhoto = PickedFile('scaled_2abed2ca-c1dd-48f2-bfa5-0b71b9b3c647.jpg', Uint8List(300 * 1024));
    await h.start(tester, size: phone, signedIn: true);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('AI')));
    await h.settle(tester);
    // A photo taken just before Android stopped the app comes back.
    expect(find.textContaining('lost.jpg（2 KB）'), findsOneWidget);

    await reveal(tester, find.text('再拍一張'));
    expect(find.text('相簿'), findsOneWidget);
    await tester.tap(find.text('再拍一張'));
    await h.settle(tester);
    expect(h.files.photoRequests, [true], reason: 'camera, not gallery');
    expect(find.textContaining('照片（300 KB）'), findsOneWidget);
    expect(find.textContaining('lost.jpg（2 KB）'), findsOneWidget, reason: 'added, not replaced');

    // The gallery adds several at once, but never past the limit of 4.
    h.files.nextGallery = [
      for (var i = 1; i <= 5; i++) PickedFile('g$i.jpg', Uint8List(1024)),
    ];
    await tester.tap(find.text('相簿'));
    await h.settle(tester);
    expect(h.files.galleryLimits, [2]);
    expect(find.byType(InputChip), findsNWidgets(4));
    expect(
      tester.widget<FilledButton>(find.ancestor(of: find.text('再拍一張'), matching: find.byWidgetPredicate((w) => w is FilledButton))).onPressed,
      isNull,
      reason: 'full: no more photos',
    );
    // Remove one; adding is possible again.
    await tester.tap(find.descendant(of: find.byType(InputChip).first, matching: find.byIcon(Icons.clear)));
    await h.settle(tester);
    expect(find.byType(InputChip), findsNWidgets(3));

    await tester.tap(find.text('開始分析'));
    await h.settle(tester);
    expect(h.ai.calls, 1);
    expect(h.ai.photoCounts, [3], reason: 'all photos go in one request');
    expect(h.state.analyses.single.kind, AiKind.foodPhoto);
    expect(find.text('分析結果（尚未寫入）'), findsOneWidget);

    await reveal(tester, find.text('拍報告並讀取'));
    expect(find.text('從相簿選報告'), findsOneWidget);
  });

  testWidgets('desktop: no camera button, photos come from files', (tester) async {
    final h = Harness();
    await h.start(tester, size: desktop, signedIn: true);
    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('AI')));
    await tester.pumpAndSettle();
    expect(find.text('拍照'), findsNothing);
    expect(find.text('拍報告並讀取'), findsNothing);
    await reveal(tester, find.text('選擇食物照片'));
    h.files.nextGallery = [PickedFile('desk.png', Uint8List(10)), PickedFile('label.png', Uint8List(10))];
    await tester.tap(find.text('選擇食物照片'));
    await h.settle(tester);
    expect(h.files.galleryLimits, [4], reason: 'several files at once');
    expect(h.files.photoRequests, isEmpty, reason: 'no camera on desktop');
    expect(find.byType(InputChip), findsNWidgets(2));
    expect(find.text('加入照片'), findsOneWidget);
  });

  testWidgets('phone / unsupported platform: Claude is shown as not supported, with the reason', (tester) async {
    final h = Harness()..claudeFake.status = statusJson('claude.ai');
    await h.start(
      tester,
      size: phone,
      signedIn: true,
      claudeSupport: const ClaudePlatformSupport.unsupported(ClaudePlatformSupport.mobileReason),
    );
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('AI')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Claude 訂閱：此平台尚未支援'), findsOneWidget);

    await chooseSource(tester, h, AiProviderKind.claude);
    expect(find.textContaining('這個平台尚未支援 Claude 訂閱分析'), findsOneWidget);
    expect(find.textContaining('官方只支援 macOS、Windows、Linux'), findsOneWidget);
    await reveal(tester, find.text('開始分析'));
    expect(analyzeEnabled(tester), isFalse, reason: 'no option that could pretend to work');
    expect(h.claudeFake.invocations, isEmpty);
    expect(h.ai.calls, 0);

    await reveal(tester, find.text('改用 GPT 訂閱'), delta: -200);
    await tester.tap(find.text('改用 GPT 訂閱'));
    await h.settle(tester);
    expect(h.state.settings.aiProvider, AiProviderKind.chatgpt);
    await reveal(tester, find.text('開始分析'));
    expect(analyzeEnabled(tester), isTrue);
  });

  testWidgets('我的: goal, body details, energy and applying the suggested calories', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone);
    await tester.runAsync(() async {
      await h.state.saveProfile(name: '', heightCm: 175);
      await h.state.addMetric(measuredAt: h.now, weightKg: 70);
    });
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('我的')));
    await h.settle(tester);
    expect(find.text('登入後可同步資料'), findsOneWidget);
    expect(find.text('175 cm'), findsOneWidget);
    expect(find.textContaining('填好性別、出生年'), findsOneWidget, reason: 'fox explains what is missing');

    // Sex via the choice dialog.
    await reveal(tester, find.text('性別'));
    await tester.tap(find.text('性別'));
    await h.settle(tester);
    await tester.tap(find.text('男'));
    await h.settle(tester);
    expect(h.state.settings.body.sex, Sex.male);

    // Birth year, target weight and date straight through state (dialogs are covered above).
    await tester.runAsync(() async {
      await h.state.saveSettings(h.state.settings.copyWith(
        body: h.state.settings.body.copyWith(
          birthYear: () => 1996,
          activity: ActivityLevel.moderate,
          targetWeightKg: () => 65,
          targetDate: () => h.state.today.addDays(100),
        ),
      ));
    });
    await h.settle(tester);
    // 10*70 + 6.25*175 - 5*30 + 5 = 1648.75 -> 1649; x1.55 = 2555.6 -> 2556
    expect(find.text('1649 kcal'), findsOneWidget);
    expect(find.text('2556 kcal'), findsOneWidget);
    // 2555.5625 - 5*7700/100 = 2170.56 -> 2171
    await reveal(tester, find.text('套用為每日熱量目標'));
    expect(find.textContaining('建議每日攝取約 2171 kcal'), findsOneWidget);
    await tester.tap(find.text('套用為每日熱量目標'));
    await h.settle(tester);
    await tester.tap(find.text('套用'));
    await h.settle(tester);
    expect(h.state.settings.goals.calories, 2171);
  });

  testWidgets('問小狐狸: ask with a suggestion, reply knows today, answer becomes a record', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone, signedIn: true);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('AI')));
    await h.settle(tester);
    await reveal(tester, find.text('開始聊天'));
    await tester.tap(find.text('開始聊天'));
    await h.settle(tester);
    expect(find.text('問小狐狸'), findsWidgets);

    await tester.tap(find.text(ChatPage.suggestions.first));
    await h.settle(tester);
    expect(find.textContaining('合計約 280 kcal'), findsOneWidget);
    final prompt = h.ai.chatPrompts.single;
    expect(prompt, contains(ChatPage.suggestions.first));
    expect(prompt, contains('熱量 已吃 0 kcal'), reason: "today's numbers go with the question");
    expect(h.state.entries, isEmpty, reason: 'chatting never writes records');

    // Follow-up keeps the conversation.
    await tester.enterText(find.byType(TextField).last, '那換成米血呢？');
    await tester.tap(find.byTooltip('送出'));
    await h.settle(tester);
    expect(h.ai.chatPrompts.last, contains('小狐狸：鹹水雞雞腿一份約 250 kcal'));
    expect(h.ai.chatPrompts.last, contains('老大：那換成米血呢？'));

    // 「記到今天」: the answer becomes a draft; nothing is written before 確認.
    await tester.tap(find.text('記到今天').last);
    await h.settle(tester);
    expect(h.ai.foodDescriptions.single, contains('問：那換成米血呢？'));
    expect(h.ai.foodDescriptions.single, contains('合計約 280 kcal'));
    expect(find.textContaining('雞腿便當'), findsOneWidget);
    expect(h.state.entries, isEmpty, reason: 'still needs confirmation');
    // Leaving without confirming writes nothing.
    await tester.tap(find.byType(CloseButton));
    await h.settle(tester);
    expect(h.state.entries, isEmpty);
    expect(h.state.analyses.first.status, AiStatus.discarded);
    expect(find.text('記到今天'), findsNWidgets(2));

    await tester.tap(find.text('記到今天').last);
    await h.settle(tester);
    await tester.tap(find.textContaining('確認寫入 1 項'));
    await h.settle(tester);
    expect(h.state.entries.single.name, '雞腿便當');
    expect(h.state.entries.single.meal, MealType.lunch, reason: 'it is noon');
    // (Both were made at the same frozen moment, so their order is open.)
    final saved = h.state.analyses.singleWhere((x) => x.id == h.state.entries.single.aiAnalysisId);
    expect(saved.status, AiStatus.confirmed);
    expect(h.state.analyses.singleWhere((x) => x.id != saved.id).status, AiStatus.discarded);
    expect(find.text('已記錄，再記一次'), findsOneWidget, reason: 'back in the chat, marked as done');
    expect(find.textContaining('已寫入 1 筆到今天的午餐'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await h.settle(tester);
    // The conversation was saved under today: reopening continues it, and the
    // history lists the day.
    await tester.tap(find.text('開始聊天'));
    await h.settle(tester);
    expect(find.text('那換成米血呢？'), findsOneWidget);
    await tester.tap(find.byTooltip('聊天紀錄'));
    await h.settle(tester);
    expect(find.textContaining('2 個問題'), findsOneWidget);
  });

  testWidgets('記到今天: an error names the source and can be retried', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone, signedIn: true);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('AI')));
    await h.settle(tester);
    await reveal(tester, find.text('開始聊天'));
    await tester.tap(find.text('開始聊天'));
    await h.settle(tester);
    await tester.tap(find.text(ChatPage.suggestions.first));
    await h.settle(tester);
    h.ai.foodError = '額度用完了';
    await tester.tap(find.text('記到今天'));
    await h.settle(tester);
    expect(find.text('GPT 訂閱：額度用完了'), findsOneWidget);
    h.ai.foodError = null;
    await tester.tap(find.text('重試'));
    await h.settle(tester);
    // Remove the only item: there is nothing left to write.
    await tester.tap(find.byTooltip('移除'));
    await h.settle(tester);
    expect(find.textContaining('沒有可以記錄的食物'), findsOneWidget);
    expect(find.textContaining('確認寫入'), findsNothing);
    expect(h.state.entries, isEmpty);
    await tester.tap(find.byType(CloseButton));
    await h.settle(tester);

    // General advice without foods is explained, not reported as a failure.
    h.ai.noFood = '只是挑選建議';
    await tester.tap(find.text('記到今天'));
    await h.settle(tester);
    expect(find.textContaining('只是挑選建議'), findsOneWidget);
    expect(find.text('重試'), findsNothing);
  });

  testWidgets('常吃組合: save a meal, add it from the form, rename and delete', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone);
    await tester.runAsync(() async {
      for (final (name, kcal) in [('蛋餅', 330.0), ('無糖豆漿', 132.0)]) {
        await h.state.addEntry(h.state.newEntry(
          day: h.state.today.addDays(-1),
          meal: MealType.breakfast,
          name: name,
          amount: 1,
          unit: '份',
          nutrition: Nutrition(calories: kcal, protein: 10, fat: 5, carbs: 20),
        ));
      }
    });
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('飲食')));
    await h.settle(tester);
    await tester.tap(find.byTooltip('前一天'));
    await h.settle(tester);
    await reveal(tester, find.byTooltip('把早餐存成常吃組合'));
    await tester.tap(find.byTooltip('把早餐存成常吃組合'));
    await h.settle(tester);
    await tester.enterText(find.widgetWithText(TextField, '蛋餅＋無糖豆漿'), '早餐店老樣子');
    await tester.tap(find.text('儲存'));
    await h.settle(tester);
    final combo = h.state.combos.single;
    expect(combo.name, '早餐店老樣子');
    expect(combo.total.calories, 462);

    // Back to today; the add form offers it. Nothing is written on cancel.
    await tester.tap(find.byTooltip('後一天'));
    await h.settle(tester);
    await tester.tap(btn('新增飲食'));
    await h.settle(tester);
    await tester.tap(find.widgetWithText(ActionChip, '早餐店老樣子'));
    await h.settle(tester);
    expect(find.textContaining('合計 462 kcal'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await h.settle(tester);
    expect(h.state.entriesOn(h.state.today), isEmpty);
    await tester.tap(find.widgetWithText(ActionChip, '早餐店老樣子'));
    await h.settle(tester);
    await tester.tap(find.text('加入 2 項'));
    await h.settle(tester);
    final added = h.state.entriesOn(h.state.today);
    expect(added.map((e) => e.name), ['蛋餅', '無糖豆漿']);
    expect(added.map((e) => e.meal).toSet(), {MealType.lunch}, reason: 'it is noon');
    expect(find.textContaining('新增飲食 ·'), findsNothing, reason: 'the form closed');

    // Manage page.
    await tester.tap(find.byTooltip('更多'));
    await h.settle(tester);
    await tester.tap(find.text('常吃組合'));
    await h.settle(tester);
    await tester.tap(find.byTooltip('組合操作'));
    await h.settle(tester);
    await tester.tap(find.text('改名'));
    await h.settle(tester);
    await tester.enterText(find.widgetWithText(TextField, '早餐店老樣子'), '巷口早餐');
    await tester.tap(find.text('儲存'));
    await h.settle(tester);
    expect(h.state.combos.single.name, '巷口早餐');
    await tester.tap(find.byTooltip('組合操作'));
    await h.settle(tester);
    await tester.tap(find.text('刪除'));
    await h.settle(tester);
    await tester.tap(find.text('刪除').last);
    await h.settle(tester);
    expect(h.state.combos, isEmpty);
    expect(h.state.entries, hasLength(4), reason: 'recorded meals stay');
    expect(find.textContaining('還沒有組合'), findsOneWidget);
  });

  testWidgets('新版提醒: shown on the home page until skipped; can be switched off', (tester) async {
    final h = Harness()..latestTag = 'v99.0.1';
    await h.start(tester, size: phone);
    await h.settle(tester);
    expect(find.text('有新版 99.0.1'), findsOneWidget);
    final asked = h.updateRequests.single;
    expect(asked.url.toString(), 'https://api.github.com/repos/oufei0508/huchi/releases/latest');
    expect(asked.headers['User-Agent'], 'Huchi', reason: 'nothing about the user');
    await tester.tap(find.byTooltip('略過這一版'));
    await h.settle(tester);
    expect(find.text('有新版 99.0.1'), findsNothing);
    expect(h.state.settings.skippedUpdate, '99.0.1');

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('我的')));
    await h.settle(tester);
    await reveal(tester, find.text('自動檢查新版'), delta: 600);
    expect(find.text('下載新版 99.0.1'), findsOneWidget, reason: 'still reachable after skipping');
    await tester.tap(find.text('自動檢查新版'));
    await h.settle(tester);
    expect(h.state.settings.checkUpdates, isFalse);
    expect(find.text('支持開發者'), findsNothing, reason: 'no sponsor page is configured yet');
  });

  testWidgets('AI 人設: rename, change style and diet; chat and titles follow', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone, signedIn: true);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('我的')));
    await h.settle(tester);
    await tester.tap(find.text('AI 人設：小狐狸'));
    await h.settle(tester);

    await tester.enterText(find.widgetWithText(TextFormField, '小狐狸'), '小貓');
    await tester.enterText(find.widgetWithText(TextFormField, '老大'), '主人');
    await reveal(tester, find.text('溫柔鼓勵'));
    await tester.tap(find.text('溫柔鼓勵'));
    await h.settle(tester);
    await reveal(tester, find.text('蛋奶素'));
    await tester.tap(find.text('蛋奶素'));
    await h.settle(tester);
    await tester.tap(find.text('儲存'));
    await h.settle(tester);
    final p = h.state.settings.persona;
    expect(p.name, '小貓');
    expect(p.userCall, '主人');
    expect(p.style, PersonaStyle.gentle);
    expect(p.diet, {DietTag.vegetarian});

    await tester.tap(find.byType(BackButton));
    await h.settle(tester);
    expect(find.text('AI 人設：小貓'), findsOneWidget);

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('AI')));
    await h.settle(tester);
    expect(find.text('問小貓'), findsOneWidget);
    await reveal(tester, find.text('開始聊天'));
    await tester.tap(find.text('開始聊天'));
    await h.settle(tester);
    await tester.tap(find.text(ChatPage.suggestions.first));
    await h.settle(tester);
    expect(h.ai.chatPrompts.single, contains('你是「小貓」'));
    expect(h.ai.chatPrompts.single, contains('蛋奶素'));
  });

  testWidgets('the source can also be switched on the settings page', (tester) async {
    final h = Harness()..claudeFake.status = statusJson('claude.ai');
    await h.start(tester, size: desktop);
    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('我的')));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('AI 分析來源'));
    await tester.ensureVisible(find.text('Claude 訂閱'));
    await tester.tap(find.text('Claude 訂閱'));
    await h.settle(tester);
    expect(h.state.settings.aiProvider, AiProviderKind.claude);
    expect(find.textContaining('Claude 訂閱：已登入：me@example.com（max）'), findsOneWidget);
    expect(find.textContaining('GPT 訂閱：尚未登入'), findsOneWidget);
  });

  testWidgets('JSON export then restore through the settings page', (tester) async {
    final h = Harness();
    await h.start(tester, size: desktop);
    await tester.runAsync(() async {
      await h.state.addMetric(measuredAt: h.now, weightKg: 70.5);
    });
    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('我的')));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('匯出 JSON 備份'));
    await tester.tap(find.text('匯出 JSON 備份'));
    await h.settle(tester);
    final exported = h.files.saved.values.single;

    await tester.runAsync(() async {
      await h.state.deleteMetric(h.state.metrics.single.id);
      await h.state.addMetric(measuredAt: h.now, weightKg: 99);
    });

    // A damaged file changes nothing.
    h.files.nextJson = PickedFile('bad.json', Uint8List.fromList(utf8.encode('{"format":"x"}')));
    await tester.tap(find.text('從 JSON 還原'));
    await h.settle(tester);
    expect(h.state.metrics.single.weightKg, 99);

    h.files.nextJson = PickedFile('good.json', exported);
    await tester.tap(find.text('從 JSON 還原'));
    await h.settle(tester);
    expect(find.text('取代本機資料並還原？'), findsOneWidget);
    expect(h.state.metrics.single.weightKg, 99, reason: 'not restored until confirmed');
    await tester.tap(find.text('取消'));
    await h.settle(tester);
    expect(h.state.metrics.single.weightKg, 99);

    await tester.tap(find.text('從 JSON 還原'));
    await h.settle(tester);
    await tester.tap(find.text('取代並還原'));
    await h.settle(tester);
    expect(h.state.metrics.single.weightKg, 70.5);
    expect(h.recovery.copies.length, 1, reason: 'recovery copy saved before replacing');
  });

  testWidgets('settings lists the open source licenses', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('我的')));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('開放原始碼授權'));
    await tester.tap(find.text('開放原始碼授權'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.textContaining('小狐狸的圖：保留所有權利'), findsOneWidget);
  });

  testWidgets('每週平均 opens from the home page; today can be included', (tester) async {
    final h = Harness();
    await h.start(tester, size: const Size(360, 720));
    final s = h.state;
    await tester.runAsync(() async {
      for (final (back, kcal) in [(0, 400.0), (1, 1600.0), (3, 2000.0)]) {
        final day = s.today.addDays(-back);
        await s.addEntry(s.newEntry(
          day: day,
          meal: MealType.lunch,
          name: '便當$back',
          amount: 1,
          unit: '份',
          nutrition: Nutrition(calories: kcal, protein: 30),
          eatenAt: s.clock.instantForLogDay(day, 9, 0),
        ));
      }
    });
    await tester.pumpAndSettle();
    await reveal(tester, find.text('本週平均 1600 kcal／天（1 天）'));
    await tester.tap(find.text('本週平均 1600 kcal／天（1 天）'));
    await tester.pumpAndSettle();
    expect(find.text('每週平均'), findsOneWidget, reason: 'the title is not repeated in the card');
    expect(find.textContaining('今天到目前 400 kcal，還沒結束'), findsOneWidget);
    await tester.ensureVisible(find.text('含今天'));
    await tester.tap(find.text('含今天'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 天的平均'), findsOneWidget);
    expect(find.text('1000 kcal'), findsOneWidget);
    expect(tester.widget<IconButton>(find.ancestor(of: find.byIcon(Icons.chevron_right), matching: find.byType(IconButton)).last).onPressed, isNull);
  });

  testWidgets('chat sees the foods logged today', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone, signedIn: true);
    await tester.runAsync(() => h.state.addEntry(h.state.newEntry(
      day: h.state.today,
      meal: MealType.breakfast,
      name: '鮪魚蛋餅',
      amount: 1,
      unit: '份',
      nutrition: const Nutrition(calories: 330, protein: 15, fat: 14, carbs: 33),
    )));
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('AI')));
    await h.settle(tester);
    await reveal(tester, find.text('開始聊天'));
    await tester.tap(find.text('開始聊天'));
    await h.settle(tester);
    await tester.tap(find.text('看我今天吃的，哪裡可以調整？'));
    await h.settle(tester);
    expect(h.ai.chatPrompts.single, contains('鮪魚蛋餅 1 份：330 kcal'));
    expect(h.ai.chatPrompts.single, contains('熱量 已吃 330 kcal'));
  });

  Future<void> openWorkoutTab(WidgetTester tester, Harness h) async {
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('運動')));
    await h.settle(tester);
  }

  testWidgets('運動: a treadmill photo is read, checked and saved', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone, signedIn: true);
    h.files.nextGallery = [PickedFile('run.jpg', Uint8List(1024))];
    h.ai.chatReply =
        '{"items":[{"kind":"cardio","name":"跑步機","durationMin":30,"distanceKm":4.2,"calories":320}],"notes":"讀自結算畫面"}';
    await openWorkoutTab(tester, h);
    expect(find.textContaining('今天還沒動喔'), findsOneWidget);
    await tester.tap(find.text('拍照記錄'));
    await h.settle(tester);
    await tester.tap(find.text('選照片'));
    await h.settle(tester);
    expect(find.text('照片 1'), findsOneWidget);
    await tester.tap(find.text('開始讀取'));
    await h.settle(tester);
    expect(h.ai.chatPrompts.single, contains('結算畫面'));
    expect(find.text('確認運動紀錄'), findsOneWidget);
    expect(find.textContaining('讀自結算畫面'), findsOneWidget);
    expect(h.state.workouts, isEmpty, reason: 'nothing is saved before confirmation');

    await reveal(tester, btn('儲存'));
    await tester.tap(btn('儲存'));
    await h.settle(tester);
    final w = h.state.workouts.single;
    expect((w.name, w.durationMin, w.distanceKm, w.calories, w.source), ('跑步機', 30.0, 4.2, 320.0, 'ai_photo'));
    expect(h.state.analyses.first.kind, AiKind.workoutPhoto);
    expect(h.state.analyses.first.status, AiStatus.confirmed);
    expect(find.text('跑步機'), findsOneWidget);
    expect(find.text('320 kcal'), findsWidgets);

    // The home page knows about it.
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('首頁')));
    await h.settle(tester);
    await reveal(tester, find.textContaining('今日運動 1 項'));
    expect(find.textContaining('消耗約 320 kcal'), findsOneWidget);
  });

  testWidgets('運動: manual entry with sets, then edit and delete', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone);
    await openWorkoutTab(tester, h);
    await tester.tap(find.text('手動新增'));
    await h.settle(tester);
    await tester.enterText(field('運動名稱'), '坐姿推胸機');
    await tester.enterText(field('組數'), '4');
    await tester.enterText(field('每組次數'), '12');
    await tester.enterText(field('重量'), '30');
    await reveal(tester, btn('儲存'));
    await tester.tap(btn('儲存'));
    await h.settle(tester);
    expect(find.text('4 組 × 12 下 · 30 kg'), findsOneWidget);

    await tester.tap(find.text('坐姿推胸機'));
    await h.settle(tester);
    await tester.enterText(field('組數'), '5');
    await reveal(tester, btn('儲存'));
    await tester.tap(btn('儲存'));
    await h.settle(tester);
    expect(h.state.workouts.single.sets, 5);

    await tester.tap(find.text('坐姿推胸機'));
    await h.settle(tester);
    await tester.tap(find.byTooltip('刪除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '刪除'));
    await h.settle(tester);
    expect(h.state.workouts, isEmpty);
  });

  testWidgets('運動: AI plan from my equipment, saved, then logged from the plan', (tester) async {
    final h = Harness();
    await h.start(tester, size: phone, signedIn: true);
    h.ai.chatReply = '{"name":"全身入門","items":['
        '{"name":"跑步機暖身","kind":"cardio","durationMin":5},'
        '{"name":"啞鈴深蹲","kind":"strength","sets":3,"reps":12,"note":"膝蓋對齊腳尖"}],'
        '"notes":"組間休息 60 秒"}';
    await openWorkoutTab(tester, h);
    await tester.tap(find.text('訓練菜單'));
    await h.settle(tester);
    await tester.tap(find.text('新增菜單'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 依我的器材排菜單'));
    await h.settle(tester);
    await tester.enterText(find.byType(TextField).first, '跑步機、啞鈴 5–20 kg');
    await reveal(tester, find.text('請 AI 排菜單'));
    await tester.tap(find.text('請 AI 排菜單'));
    await h.settle(tester);
    expect(h.ai.chatPrompts.single, contains('使用者器材：跑步機、啞鈴 5–20 kg'));
    expect(find.text('新菜單'), findsOneWidget);
    expect(find.text('啞鈴深蹲'), findsOneWidget);
    expect(h.state.plans, isEmpty, reason: 'the AI plan is only saved by the user');

    await reveal(tester, find.text('儲存菜單'));
    await tester.tap(find.text('儲存菜單'));
    await h.settle(tester);
    expect(h.state.plans.single.source, 'ai');
    expect(h.state.settings.gymEquipment, '跑步機、啞鈴 5–20 kg');
    expect(h.state.analyses.first.status, AiStatus.confirmed);

    await tester.tap(find.text('全身入門'));
    await h.settle(tester);
    await tester.tap(find.text('照這份菜單記錄今天'));
    await h.settle(tester);
    // Skip the warm-up; log only the squats.
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    await reveal(tester, find.text('儲存勾選的項目'));
    await tester.tap(find.text('儲存勾選的項目'));
    await h.settle(tester);
    final w = h.state.workouts.single;
    expect((w.name, w.sets, w.reps, w.source, w.kind), ('啞鈴深蹲', 3, 12, 'plan', WorkoutKind.strength));
  });
}
