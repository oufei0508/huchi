import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/services/backup_service.dart';

class CloudBackupInfo {
  const CloudBackupInfo({
    required this.id,
    required this.name,
    required this.size,
    required this.createdAt,
    required this.sha256,
    this.device = '',
  });

  final String id;
  final String name;
  final int size;
  final DateTime createdAt;

  /// Lower-case hex SHA-256 of the file content.
  final String sha256;
  final String device;
}

class CloudException implements Exception {
  CloudException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Remote backup storage contract; Google Drive is one implementation.
abstract interface class CloudBackupRepository {
  /// Newest first.
  Future<List<CloudBackupInfo>> list();

  /// Uploads a new, separate version and verifies what the server stored.
  Future<CloudBackupInfo> upload(Uint8List bytes, {required String device});

  /// Downloads and verifies size + SHA-256 before returning the bytes.
  Future<Uint8List> download(CloudBackupInfo info);

  /// Removes one backup (used to keep only the newest automatic ones).
  Future<void> delete(CloudBackupInfo info);
}

typedef TokenSource = Future<String> Function({bool forceRefresh});

/// Google Drive v3 REST, restricted to the hidden appDataFolder space.
class DriveBackupRepository implements CloudBackupRepository {
  DriveBackupRepository(this._token, {http.Client? client, DateTime Function()? clock})
    : _http = client ?? http.Client(),
      _clock = clock ?? DateTime.now;

  final TokenSource _token;
  final http.Client _http;
  final DateTime Function() _clock;

  static const _api = 'https://www.googleapis.com/drive/v3/files';
  static const _upload = 'https://www.googleapis.com/upload/drive/v3/files';
  static const _fields = 'id,name,size,createdTime,sha256Checksum,appProperties';
  static const _maxPages = 20;

  /// Sends a request; on 401 refreshes the token exactly once and retries.
  Future<http.Response> _send(
    http.Request Function() build, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    Future<http.Response> once(bool force) async {
      final req = build()
        ..headers['Authorization'] = 'Bearer ${await _token(forceRefresh: force)}';
      return http.Response.fromStream(await _http.send(req).timeout(timeout));
    }

    var res = await once(false);
    if (res.statusCode == 401) res = await once(true);
    return res;
  }

  /// User-facing error that never includes the raw response body.
  static CloudException _error(String what, http.Response res) {
    String? reason;
    try {
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      final err = j is Map ? j['error'] : null;
      if (err is Map) {
        final errors = err['errors'];
        if (errors is List && errors.isNotEmpty && errors.first is Map) {
          reason = (errors.first as Map)['reason'] as String?;
        }
        reason ??= err['status'] as String?;
      }
    } catch (_) {}
    final hint = switch (res.statusCode) {
      401 => '授權已失效，請登出後重新登入 Google',
      403 => '沒有權限：請確認已啟用 Google Drive API、帳號在 Test users 內，並已授予備份權限',
      404 => '找不到該備份，請重新整理清單',
      429 => '請求過於頻繁，請稍後再試',
      >= 500 => 'Google 服務暫時異常，請稍後再試',
      _ => '請稍後再試',
    };
    return CloudException(
      '$what失敗（HTTP ${res.statusCode}${reason == null ? '' : '，$reason'}）：$hint',
    );
  }

  static CloudBackupInfo? _info(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], name = raw['name'];
    final size = int.tryParse('${raw['size']}');
    final created = DateTime.tryParse('${raw['createdTime']}');
    final props = raw['appProperties'];
    final sha = raw['sha256Checksum'] ?? (props is Map ? props['sha256'] : null);
    if (id is! String || name is! String || size == null || created == null) {
      return null;
    }
    if (sha is! String || sha.length != 64) return null;
    return CloudBackupInfo(
      id: id,
      name: name,
      size: size,
      createdAt: created.toUtc(),
      sha256: sha.toLowerCase(),
      device: props is Map && props['device'] is String
          ? props['device'] as String
          : '',
    );
  }

  @override
  Future<List<CloudBackupInfo>> list() async {
    final out = <CloudBackupInfo>[];
    final seenTokens = <String>{};
    String? page;
    for (var i = 0; i < _maxPages; i++) {
      final uri = Uri.parse(_api).replace(
        queryParameters: {
          'spaces': 'appDataFolder',
          'pageSize': '100',
          'orderBy': 'createdTime desc',
          'fields': 'nextPageToken,files($_fields)',
          'q': "(${[BackupService.format, ...BackupService.legacyFormats].map((k) => "appProperties has { key='kind' and value='$k' }").join(' or ')}) and trashed = false",
          'pageToken': ?page,
        },
      );
      final res = await _send(() => http.Request('GET', uri));
      if (res.statusCode != 200) throw _error('讀取雲端備份清單', res);
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is! Map) throw CloudException('雲端清單格式不符預期');
      for (final f in (j['files'] as List? ?? const [])) {
        final info = _info(f);
        if (info != null) out.add(info);
      }
      final next = j['nextPageToken'];
      if (next is! String || next.isEmpty) break;
      // A repeated token would loop forever.
      if (!seenTokens.add(next)) throw CloudException('雲端清單分頁異常，請稍後再試');
      page = next;
    }
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  @override
  Future<CloudBackupInfo> upload(
    Uint8List bytes, {
    required String device,
  }) async {
    if (bytes.length > BackupService.maxBytes) {
      throw CloudException('備份超過 50 MB 上限');
    }
    final digest = BackupService.sha256Hex(bytes);
    final now = _clock().toUtc();
    final name =
        'huchi-${now.year}${_two(now.month)}${_two(now.day)}-'
        '${_two(now.hour)}${_two(now.minute)}${_two(now.second)}Z.json';
    final metadata = utf8.encode(
      jsonEncode({
        'name': name,
        'parents': ['appDataFolder'],
        'mimeType': 'application/json',
        'appProperties': {
          'kind': BackupService.format,
          'sha256': digest,
          'bytes': '${bytes.length}',
          'device': device,
        },
      }),
    );
    final start = await _send(
      () =>
          http.Request(
              'POST',
              Uri.parse('$_upload?uploadType=resumable&fields=$_fields'),
            )
            ..headers['Content-Type'] = 'application/json; charset=UTF-8'
            ..headers['X-Upload-Content-Type'] = 'application/json'
            ..headers['X-Upload-Content-Length'] = '${bytes.length}'
            ..bodyBytes = metadata,
    );
    if (start.statusCode != 200) throw _error('建立上傳工作', start);
    final session = Uri.tryParse(start.headers['location'] ?? '');
    // The session URL carries upload authority: only accept Google's host.
    if (session == null ||
        session.scheme != 'https' ||
        session.host != 'www.googleapis.com') {
      throw CloudException('Google 回傳了無效的上傳位址，已中止');
    }
    final http.Response put;
    try {
      put = await _send(
        () => http.Request('PUT', session)
          ..headers['Content-Type'] = 'application/json'
          ..bodyBytes = bytes,
        timeout: const Duration(minutes: 5),
      );
    } on TimeoutException {
      // The server may or may not have stored it; do not blindly resend.
      throw CloudException('上傳逾時，無法確認是否完成。請先重新整理清單確認，再決定是否重試。');
    }
    if (put.statusCode != 200 && put.statusCode != 201) {
      throw _error('上傳備份', put);
    }
    final info = _info(jsonDecode(utf8.decode(put.bodyBytes)));
    if (info == null || info.size != bytes.length || info.sha256 != digest) {
      throw CloudException('上傳後校驗不符（大小或 SHA-256），這份雲端備份不可信，請重新上傳');
    }
    return info;
  }

  @override
  Future<void> delete(CloudBackupInfo info) async {
    final res = await _send(
      () => http.Request('DELETE', Uri.parse('$_api/${Uri.encodeComponent(info.id)}')),
    );
    // 404: already gone, which is what we wanted.
    if (res.statusCode != 204 && res.statusCode != 200 && res.statusCode != 404) {
      throw _error('刪除舊備份', res);
    }
  }

  @override
  Future<Uint8List> download(CloudBackupInfo info) async {
    if (info.size > BackupService.maxBytes) {
      throw CloudException('雲端備份超過 50 MB 上限');
    }
    final uri = Uri.parse('$_api/${Uri.encodeComponent(info.id)}?alt=media');
    final res = await _send(
      () => http.Request('GET', uri),
      timeout: const Duration(minutes: 5),
    );
    if (res.statusCode != 200) throw _error('下載備份', res);
    final bytes = res.bodyBytes;
    if (bytes.length != info.size) {
      throw CloudException('下載的檔案大小不符，本機資料未變更');
    }
    if (BackupService.sha256Hex(bytes) != info.sha256) {
      throw CloudException('下載的檔案 SHA-256 校驗失敗，本機資料未變更');
    }
    return bytes;
  }
}
