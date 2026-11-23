/// Strict typed access to a SQLite / backup row. Every failure is a
/// [FormatException] naming the table and column so a damaged backup is
/// rejected with a useful message before anything touches the database.
class RowReader {
  RowReader(this.table, this.row);

  final String table;
  final Map<String, Object?> row;

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  static bool isUuid(Object? v) => v is String && _uuid.hasMatch(v);

  Never _fail(String column, String why) =>
      throw FormatException('$table.$column $why');

  String id([String column = 'id']) {
    final v = row[column];
    if (!isUuid(v)) _fail(column, '不是有效的 UUID');
    return v as String;
  }

  String? idOrNull(String column) => row[column] == null ? null : id(column);

  String text(String column, {int max = 4000}) {
    final v = row[column];
    if (v is! String) _fail(column, '必須是文字');
    if (v.length > max) _fail(column, '長度超過 $max');
    return v;
  }

  String? textOrNull(String column, {int max = 4000}) =>
      row[column] == null ? null : text(column, max: max);

  double number(String column, {double min = 0, double max = 1e9}) {
    final v = row[column];
    if (v is! num || !v.isFinite) _fail(column, '必須是數字');
    if (v < min || v > max) _fail(column, '超出範圍 ($min–$max)');
    return v.toDouble();
  }

  double? numberOrNull(String column, {double min = 0, double max = 1e9}) =>
      row[column] == null ? null : number(column, min: min, max: max);

  int integer(String column, {int min = 0, int max = 1 << 52}) {
    final v = row[column];
    if (v is! int) _fail(column, '必須是整數');
    if (v < min || v > max) _fail(column, '超出範圍');
    return v;
  }

  DateTime time(String column) => DateTime.fromMillisecondsSinceEpoch(
    integer(column, max: 32503680000000), // year 3000
    isUtc: true,
  );

  DateTime? timeOrNull(String column) =>
      row[column] == null ? null : time(column);

  bool flag(String column) => integer(column, max: 1) == 1;
}

/// Sync-ready bookkeeping columns shared by every table.
class RecordMeta {
  const RecordMeta({
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncVersion = 0,
  });

  factory RecordMeta.fresh(DateTime now) =>
      RecordMeta(createdAt: now.toUtc(), updatedAt: now.toUtc());

  factory RecordMeta.read(RowReader r) => RecordMeta(
    createdAt: r.time('created_at'),
    updatedAt: r.time('updated_at'),
    deletedAt: r.timeOrNull('deleted_at'),
    syncVersion: r.integer('sync_version'),
  );

  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int syncVersion;

  bool get isDeleted => deletedAt != null;

  /// A local edit: bumps updatedAt and the version a future sync would compare.
  RecordMeta touched(DateTime now) => RecordMeta(
    createdAt: createdAt,
    updatedAt: now.toUtc(),
    deletedAt: deletedAt,
    syncVersion: syncVersion + 1,
  );

  RecordMeta deleted(DateTime now) => RecordMeta(
    createdAt: createdAt,
    updatedAt: now.toUtc(),
    deletedAt: now.toUtc(),
    syncVersion: syncVersion + 1,
  );

  Map<String, Object?> toRow() => {
    'created_at': createdAt.millisecondsSinceEpoch,
    'updated_at': updatedAt.millisecondsSinceEpoch,
    'deleted_at': deletedAt?.millisecondsSinceEpoch,
    'sync_version': syncVersion,
  };
}
