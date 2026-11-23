import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shiji/core/models/ai_persona.dart';
import 'package:shiji/core/models/app_settings.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/models/reminders.dart';
import 'package:shiji/core/services/backup_service.dart';
import 'package:shiji/core/services/barcode_lookup.dart';
import 'package:shiji/core/services/reminder_scheduler.dart';

import 'support/helpers.dart';

Map<String, Object?> _off({
  Map<String, Object?> nutriments = const {
    'energy-kcal_100g': 52,
    'proteins_100g': 3.2,
    'fat_100g': 1.8,
    'carbohydrates_100g': 6.1,
    'sugars_100g': 6.1,
    'sodium_100g': 0.05,
  },
  Object? serving = 200,
  String quantity = '200 ml',
}) => {
  'status': 1,
  'product': {
    'product_name': 'Soy milk',
    'product_name_zh': '無糖豆漿',
    'brands': '義美, I-Mei',
    'quantity': quantity,
    'serving_quantity': serving,
    'nutriments': nutriments,
  },
};

class FakeScheduler implements ReminderScheduler {
  bool granted = true;
  final List<List<DailyReminder>> applied = [];
  @override
  bool get supported => true;
  @override
  Future<bool> requestPermission() async => granted;
  @override
  Future<void> apply(List<DailyReminder> items, String timeZone) async => applied.add(items);
}

void main() {
  group('barcode lookup (Open Food Facts)', () {
    test('per-serving nutrition, Chinese name with brand, ml and sodium in mg', () {
      final p = BarcodeLookup.parse('4710088410217', _off())!;
      expect(p.name, '義美 無糖豆漿');
      expect(p.amount, 200);
      expect(p.unit, 'ml');
      expect(p.nutrition.calories, closeTo(104, 1e-9));
      expect(p.nutrition.protein, closeTo(6.4, 1e-9));
      expect(p.nutrition.sodium, closeTo(100, 1e-9), reason: '0.05 g/100 g -> 100 mg per 200 ml');
    });

    test('kJ only, no serving size: 100 g of energy converted', () {
      final p = BarcodeLookup.parse(
        '12345678',
        _off(
          nutriments: const {'energy_100g': 418.4, 'proteins_100g': 1, 'fat_100g': 1, 'carbohydrates_100g': 20},
          serving: null,
          quantity: '300 g',
        ),
      )!;
      expect(p.amount, 100);
      expect(p.unit, 'g');
      expect(p.nutrition.calories, closeTo(100, 1e-9));
    });

    test('unknown products or missing nutrition give null', () {
      expect(BarcodeLookup.parse('12345678', {'status': 0}), isNull);
      expect(BarcodeLookup.parse('12345678', _off(nutriments: const {'proteins_100g': 1})), isNull);
    });

    test('only the code is sent, with a generic client name; 404 means not found', () async {
      late http.Request seen;
      final lookup = BarcodeLookup(client: MockClient((r) async {
        seen = r;
        return http.Response('{"status":0}', 404);
      }));
      expect(await lookup.find('4710088410217'), isNull);
      expect(seen.url.host, 'world.openfoodfacts.org');
      expect(seen.url.path, '/api/v2/product/4710088410217.json');
      expect(seen.headers['User-Agent'], startsWith('Huchi/'));
      expect(() => lookup.find('12ab'), throwsA(isA<BarcodeLookupException>()));
    });

    test('a found product is parsed from the network response', () async {
      final lookup = BarcodeLookup(client: MockClient((_) async =>
          http.Response.bytes(utf8.encode(jsonEncode(_off())), 200)));
      expect((await lookup.find('4710088410217'))!.name, '義美 無糖豆漿');
    });

    test('a saved food remembers its barcode for the next scan', () async {
      final now = DateTime.utc(2026, 11, 24, 4);
      final s = await openState(now: () => now);
      await s.addEntry(
        s.newEntry(
          day: s.today,
          meal: MealType.breakfast,
          name: '義美 無糖豆漿',
          amount: 200,
          unit: 'ml',
          nutrition: const Nutrition(calories: 104, protein: 6.4, fat: 3.6, carbs: 12.2),
        ),
        barcode: '4710088410217',
      );
      expect(s.presetByBarcode('4710088410217')?.name, '義美 無糖豆漿');
      expect(s.presetByBarcode('0000000000'), isNull);
      // ...and it survives the backup round trip.
      final copy = await openState(now: () => now);
      await copy.restoreBackup(BackupService.parse(await s.backup.exportBytes()));
      expect(copy.presetByBarcode('4710088410217'), isNotNull);
    });
  });

  group('reminders', () {
    test('times are stored with the settings; off = empty', () {
      final s = AppSettings.defaults('Asia/Taipei').copyWith(
        reminders: const Reminders().set(ReminderKind.breakfast, 7 * 60 + 45).set(ReminderKind.weigh, 7 * 60),
      );
      final back = AppSettings.fromMap(s.toMap(), AppSettings.defaults('UTC')).reminders;
      expect(back.isOn(ReminderKind.breakfast), isTrue);
      expect(back.minutesOf(ReminderKind.breakfast), 7 * 60 + 45);
      expect(back.isOn(ReminderKind.lunch), isFalse);
      expect(s.toMap()['reminder_lunch'], '');
      expect(() => AppSettings.fromMap({'reminder_dinner': '25:00'}, AppSettings.defaults('UTC')), throwsFormatException);
    });

    test('turning one on asks permission, schedules it with the persona wording', () async {
      final now = DateTime.utc(2026, 11, 24, 4);
      final s = await openState(now: () => now);
      await s.saveSettings(s.settings.copyWith(persona: AiPersona.defaults.copyWith(name: '小貓', userCall: '主人')));
      final fake = FakeScheduler();
      final service = ReminderService(state: s, scheduler: fake)..start();
      expect(await service.set(ReminderKind.dinner, on: true, minutes: 18 * 60 + 30), isTrue);
      final last = fake.applied.last.single;
      expect(last.minutes, 18 * 60 + 30);
      expect(last.title, '小貓提醒你');
      expect(last.body, '主人，晚餐吃了什麼？跟本神使說說吧。');

      // Refused permission: nothing changes.
      fake.granted = false;
      expect(await service.set(ReminderKind.lunch, on: true), isFalse);
      expect(s.settings.reminders.isOn(ReminderKind.lunch), isFalse);

      // Turning it off schedules nothing.
      await service.set(ReminderKind.dinner, on: false);
      expect(fake.applied.last, isEmpty);
    });
  });
}
