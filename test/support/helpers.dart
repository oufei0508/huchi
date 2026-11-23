import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:shiji/app/app_state.dart';
import 'package:shiji/core/database/app_database.dart';
import 'package:shiji/core/models/records.dart';
import 'package:shiji/core/repositories/sqlite_store.dart';
import 'package:shiji/features/cloud/recovery_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_rsa_key.dart';

/// Fresh in-memory SQLite with the production schema.
Future<SqliteStore> openMemoryStore({DateTime Function()? clock}) async {
  sqfliteFfiInit();
  final db = await AppDatabase.open(
    factory: databaseFactoryFfiNoIsolate,
    path: inMemoryDatabasePath,
    singleInstance: false, // each test store is its own database
  );
  return SqliteStore(db, clock: clock);
}

/// Production schema on a real file (for reopen tests).
Future<Database> openFileDatabase(String path) {
  sqfliteFfiInit();
  return AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: path);
}

class MemoryRecoveryStore implements RecoveryStore {
  bool failWrites = false;
  final List<Uint8List> copies = [];

  @override
  Future<void> save(Uint8List backupJson) async {
    if (failWrites) throw StateError('disk full');
    copies.add(backupJson);
  }

  @override
  Future<RecoveryCopy?> latest() async =>
      copies.isEmpty ? null : RecoveryCopy(DateTime.utc(2026), copies.last);
}

Future<AppState> openState({
  DateTime Function()? now,
  MemoryRecoveryStore? recovery,
  String zone = 'Asia/Taipei',
}) async {
  final state = AppState(
    store: await openMemoryStore(clock: now),
    recovery: recovery ?? MemoryRecoveryStore(),
    deviceTimeZone: zone,
    now: now,
  );
  await state.load();
  return state;
}

RecordMeta meta([DateTime? at]) => RecordMeta.fresh(at ?? DateTime.utc(2026, 10, 1));

BodyMetric weight(DateTime at, double kg, {double? fat}) => BodyMetric(
  id: SqliteStore.newId(),
  meta: meta(),
  measuredAt: at,
  weightKg: kg,
  bodyFatPct: fat,
);

FoodEntry food(
  DateTime at,
  String name,
  double kcal, {
  MealType meal = MealType.lunch,
  double p = 10,
  double f = 5,
  double c = 20,
  double amount = 100,
}) => FoodEntry(
  id: SqliteStore.newId(),
  meta: meta(),
  eatenAt: at,
  meal: meal,
  name: name,
  amount: amount,
  unit: 'g',
  nutrition: Nutrition(calories: kcal, protein: p, fat: f, carbs: c),
);

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

Uint8List _bytes(BigInt v, int length) {
  final out = Uint8List(length);
  for (var i = length - 1; i >= 0; i--) {
    out[i] = (v & BigInt.from(0xff)).toInt();
    v >>= 8;
  }
  return out;
}

final _n = BigInt.parse(testRsaModulusHex, radix: 16);
final _d = BigInt.parse(testRsaPrivateExponentHex, radix: 16);

Map<String, Object?> testJwks({String kid = 'test-key'}) => {
  'keys': [
    {
      'kty': 'RSA',
      'use': 'sig',
      'alg': 'RS256',
      'kid': kid,
      'n': _b64(_bytes(_n, 256)),
      'e': 'AQAB',
    },
  ],
};

/// Signs a JWT with the throwaway test key (RSASSA-PKCS1-v1_5 / SHA-256).
String signTestJwt(Map<String, Object?> claims, {String kid = 'test-key'}) {
  final input =
      '${_b64(utf8.encode(jsonEncode({'alg': 'RS256', 'typ': 'JWT', 'kid': kid})))}.'
      '${_b64(utf8.encode(jsonEncode(claims)))}';
  const prefix = [
    0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, //
    0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20,
  ];
  final t = [...prefix, ...sha256.convert(ascii.encode(input)).bytes];
  final em = Uint8List(256)
    ..[1] = 1
    ..fillRange(2, 256 - t.length - 1, 0xff)
    ..setRange(256 - t.length, 256, t);
  final m = em.fold(BigInt.zero, (v, b) => (v << 8) | BigInt.from(b));
  return '$input.${_b64(_bytes(m.modPow(_d, _n), 256))}';
}
