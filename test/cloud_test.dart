import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shiji/core/services/backup_service.dart';
import 'package:shiji/core/services/secret_store.dart';
import 'package:shiji/features/auth/oauth_support.dart';
import 'package:shiji/features/cloud/drive_backup_repository.dart';
import 'package:shiji/features/cloud/google_auth.dart';

/// In-memory stand-in for the Drive v3 endpoints the app uses.
class FakeDrive {
  final Map<String, ({Map<String, Object?> meta, Uint8List bytes})> files = {};
  final List<http.Request> requests = [];
  final List<String> tokensSeen = [];
  int rejectNext401 = 0;
  int pageSize = 100;
  bool corruptDownload = false;
  bool wrongChecksumOnUpload = false;
  String sessionHost = 'www.googleapis.com';
  bool loopPages = false;
  Map<String, Object?>? _pendingMeta;
  int _seq = 0;

  Map<String, Object?> _json(String id) {
    final f = files[id]!;
    return {
      'id': id,
      'name': f.meta['name'],
      'size': '${f.bytes.length}',
      'createdTime': '2026-10-0${(int.parse(id.substring(1)) % 9) + 1}T00:00:00.000Z',
      'sha256Checksum': wrongChecksumOnUpload
          ? 'f' * 64
          : BackupService.sha256Hex(f.bytes),
      'appProperties': f.meta['appProperties'],
    };
  }

  http.Client get client => MockClient((req) async {
    requests.add(req);
    tokensSeen.add(req.headers['Authorization'] ?? '');
    if (rejectNext401 > 0) {
      rejectNext401--;
      return http.Response('{"error":{"status":"UNAUTHENTICATED","message":"secret detail"}}', 401);
    }
    final u = req.url;
    if (u.path == '/upload/drive/v3/files' && req.method == 'POST') {
      _pendingMeta = jsonDecode(req.body) as Map<String, Object?>;
      return http.Response('', 200, headers: {'location': 'https://$sessionHost/upload/session/abc'});
    }
    if (u.path == '/upload/session/abc' && req.method == 'PUT') {
      final id = 'f${++_seq}';
      files[id] = (meta: _pendingMeta!, bytes: req.bodyBytes);
      return http.Response.bytes(utf8.encode(jsonEncode(_json(id))), 200);
    }
    if (u.path == '/drive/v3/files' && req.method == 'GET') {
      final ids = files.keys.toList();
      final start = int.tryParse(u.queryParameters['pageToken'] ?? '0') ?? 0;
      final end = (start + pageSize).clamp(0, ids.length);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'files': [for (final id in ids.sublist(start, end)) _json(id)],
            if (loopPages) 'nextPageToken': '0' else if (end < ids.length) 'nextPageToken': '$end',
          }),
        ),
        200,
      );
    }
    if (u.path.startsWith('/drive/v3/files/') && u.queryParameters['alt'] == 'media') {
      final f = files[u.pathSegments.last];
      if (f == null) return http.Response('{}', 404);
      final bytes = Uint8List.fromList(f.bytes);
      if (corruptDownload) bytes[bytes.length ~/ 2] ^= 0x01;
      return http.Response.bytes(bytes, 200);
    }
    return http.Response('{}', 404);
  });
}

void main() {
  late FakeDrive drive;
  var refreshes = 0;
  Future<String> token({bool forceRefresh = false}) async {
    if (forceRefresh) refreshes++;
    return 'tok$refreshes';
  }

  DriveBackupRepository repo() => DriveBackupRepository(
    token,
    client: drive.client,
    clock: () => DateTime.utc(2026, 10, 6, 1, 2, 3),
  );
  final payload = Uint8List.fromList(utf8.encode('{"備份":"中文內容 ✓"}'));

  setUp(() {
    drive = FakeDrive();
    refreshes = 0;
  });

  group('Google Drive appDataFolder backup', () {
    test('upload stores a new version with metadata and verifies checksum', () async {
      final info = await repo().upload(payload, device: 'windows');
      expect(info.name, 'huchi-20261006-010203Z.json');
      expect(info.size, payload.length, reason: 'UTF-8 byte length, not characters');
      expect(info.sha256, BackupService.sha256Hex(payload));

      final start = drive.requests.first;
      expect(start.url.queryParameters['uploadType'], 'resumable');
      expect(start.headers['X-Upload-Content-Length'], '${payload.length}');
      final meta = jsonDecode(start.body) as Map<String, Object?>;
      expect(meta['parents'], ['appDataFolder']);
      expect((meta['appProperties'] as Map)['sha256'], info.sha256);
      expect((meta['appProperties'] as Map)['device'], 'windows');
      expect(drive.files.values.single.bytes, payload);

      // Every upload is an independent version.
      await repo().upload(payload, device: 'android');
      expect(drive.files.length, 2);
    });

    test('upload whose stored checksum differs is reported as untrusted', () async {
      drive.wrongChecksumOnUpload = true;
      await expectLater(
        repo().upload(payload, device: 'x'),
        throwsA(isA<CloudException>().having((e) => e.message, 'message', contains('校驗'))),
      );
    });

    test('a non-Google upload session URL is refused', () async {
      drive.sessionHost = 'evil.example.com';
      await expectLater(repo().upload(payload, device: 'x'), throwsA(isA<CloudException>()));
      expect(drive.requests.where((r) => r.method == 'PUT'), isEmpty);
    });

    test('list follows pages, sorts newest first and queries only app data', () async {
      for (var i = 0; i < 5; i++) {
        await repo().upload(Uint8List.fromList([...payload, i]), device: 'd$i');
      }
      drive
        ..pageSize = 2
        ..requests.clear();
      final list = await repo().list();
      expect(list.length, 5);
      expect(drive.requests.length, 3);
      final sorted = [...list]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      expect(list.map((b) => b.id), sorted.map((b) => b.id));
      expect(drive.requests.first.url.queryParameters['spaces'], 'appDataFolder');
    });

    test('a repeating page token cannot loop forever', () async {
      await repo().upload(payload, device: 'x');
      drive.loopPages = true;
      await expectLater(repo().list(), throwsA(isA<CloudException>()));
    });

    test('download verifies size and SHA-256', () async {
      final info = await repo().upload(payload, device: 'x');
      expect(await repo().download(info), payload);
      drive.corruptDownload = true;
      await expectLater(
        repo().download(info),
        throwsA(isA<CloudException>().having((e) => e.message, 'message', contains('SHA-256'))),
      );
      drive.corruptDownload = false;
      final wrongSize = CloudBackupInfo(
        id: info.id,
        name: info.name,
        size: info.size + 1,
        createdAt: info.createdAt,
        sha256: info.sha256,
      );
      await expectLater(repo().download(wrongSize), throwsA(isA<CloudException>()));
    });

    test('401 refreshes the token exactly once and hides the raw response', () async {
      await repo().upload(payload, device: 'x');
      drive
        ..rejectNext401 = 1
        ..tokensSeen.clear();
      expect((await repo().list()).length, 1);
      expect(refreshes, 1);
      expect(drive.tokensSeen, ['Bearer tok0', 'Bearer tok1']);

      drive.rejectNext401 = 2; // still rejected after one refresh
      try {
        await repo().list();
        fail('expected CloudException');
      } on CloudException catch (e) {
        expect(e.message, contains('401'));
        expect(e.message, isNot(contains('secret detail')));
      }
      expect(refreshes, 2);
    });

    test('oversized payloads are refused locally', () async {
      final big = Uint8List(BackupService.maxBytes + 1);
      await expectLater(repo().upload(big, device: 'x'), throwsA(isA<CloudException>()));
      expect(drive.requests, isEmpty);
    });
  });

  group('Google desktop OAuth', () {
    late MemorySecretStore secrets;
    late List<Map<String, String>> tokenForms;
    Uri? authUrl;
    String? stateOverride;
    var grantedScope = DesktopGoogleAuth.scopes;
    String? refreshError;
    var now = DateTime.utc(2026, 10, 6);

    String fakeIdToken() {
      String b(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
      return '${b({'alg': 'RS256'})}.${b({'email': 'me@gmail.com', 'sub': '1'})}.sig';
    }

    DesktopGoogleAuth build() => DesktopGoogleAuth(
      secrets,
      clock: () => now,
      launchBrowser: (url) async {
        authUrl = url;
        final cb = Uri.parse(url.queryParameters['redirect_uri']!).replace(
          queryParameters: {
            'code': 'g-code',
            'state': stateOverride ?? url.queryParameters['state']!,
          },
        );
        unawaited(() async {
          final c = HttpClient();
          await (await (await c.getUrl(cb)).close()).drain<void>();
          c.close();
        }());
        return true;
      },
      client: MockClient((req) async {
        if (req.url == DesktopGoogleAuth.revokeEndpoint) return http.Response('', 200);
        tokenForms.add(req.bodyFields);
        if (req.bodyFields['grant_type'] == 'refresh_token') {
          if (refreshError != null) {
            return http.Response(jsonEncode({'error': refreshError, 'error_description': 'raw'}), 400);
          }
          return http.Response(jsonEncode({'access_token': 'g-access-2', 'expires_in': 3600}), 200);
        }
        return http.Response(
          jsonEncode({
            'access_token': 'g-access-1',
            'refresh_token': 'g-refresh',
            'expires_in': 3600,
            'scope': grantedScope,
            'id_token': fakeIdToken(),
          }),
          200,
        );
      }),
    );

    Future<DesktopGoogleAuth> configured() async {
      final a = build();
      await a.saveConfig(
        const GoogleOAuthConfig(
          desktopClientId: '123-abc.apps.googleusercontent.com',
          desktopClientSecret: 'desktop-secret',
        ),
      );
      return a;
    }

    setUp(() {
      secrets = MemorySecretStore();
      tokenForms = [];
      authUrl = null;
      stateOverride = null;
      grantedScope = DesktopGoogleAuth.scopes;
      refreshError = null;
      now = DateTime.utc(2026, 10, 6);
    });

    test('loopback + PKCE S256 + state, only the appdata Drive scope', () async {
      final a = await configured();
      await a.signIn();
      expect(a.accountEmail, 'me@gmail.com');
      final q = authUrl!.queryParameters;
      expect(authUrl!.host, 'accounts.google.com');
      expect(q['redirect_uri'], matches(r'^http://127\.0\.0\.1:\d+/$'));
      expect(q['code_challenge_method'], 'S256');
      expect(q['access_type'], 'offline');
      expect(q['scope'], 'openid email https://www.googleapis.com/auth/drive.appdata');
      final form = tokenForms.single;
      expect(Pkce.fromVerifier(form['code_verifier']!).challenge, q['code_challenge']);
      expect(form['redirect_uri'], q['redirect_uri']);
      expect(await a.accessToken(), 'g-access-1');

      // Secrets are in secure storage, and a new instance restores offline.
      expect(secrets.values['google.desktop_tokens'], contains('g-refresh'));
      expect(secrets.values['google.config'], contains('desktop-secret'));
      final b = build();
      await b.restore();
      expect(b.isConfigured && b.isSignedIn, isTrue);
      expect(await b.accessToken(), 'g-access-2', reason: 'refreshed on demand');
    });

    test('wrong state and missing Drive scope are rejected', () async {
      final a = await configured();
      stateOverride = 'forged';
      await expectLater(a.signIn(), throwsA(isA<OAuthException>()));
      expect(tokenForms, isEmpty);
      stateOverride = null;
      grantedScope = 'openid email';
      await expectLater(a.signIn(), throwsA(isA<OAuthException>()));
      expect(a.isSignedIn, isFalse);
    });

    test('refresh is shared, forced on demand, and invalid_grant signs out', () async {
      final a = await configured();
      await a.signIn();
      now = now.add(const Duration(hours: 2));
      final t = await Future.wait([a.accessToken(), a.accessToken()]);
      expect(t, ['g-access-2', 'g-access-2']);
      expect(tokenForms.where((f) => f['grant_type'] == 'refresh_token').length, 1);
      await a.accessToken(forceRefresh: true);
      expect(tokenForms.where((f) => f['grant_type'] == 'refresh_token').length, 2);

      refreshError = 'invalid_grant';
      try {
        await a.accessToken(forceRefresh: true);
        fail('expected OAuthException');
      } on OAuthException catch (e) {
        expect(e.message, isNot(contains('raw')));
      }
      expect(a.isSignedIn, isFalse);
      expect(secrets.values.containsKey('google.desktop_tokens'), isFalse);
    });

    test('desktop client JSON import validates the file type', () {
      final c = GoogleOAuthConfig.fromDesktopClientFile(
        '{"installed":{"client_id":"1-a.apps.googleusercontent.com","client_secret":"s"}}',
      );
      expect(c.desktopClientId, '1-a.apps.googleusercontent.com');
      expect(
        () => GoogleOAuthConfig.fromDesktopClientFile('{"web":{"client_id":"x"}}'),
        throwsA(isA<OAuthException>()),
      );
      expect(() => GoogleOAuthConfig.fromDesktopClientFile('nope'), throwsA(isA<OAuthException>()));
      expect(GoogleOAuthConfig.looksLikeClientId('1-a.apps.googleusercontent.com'), isTrue);
      expect(GoogleOAuthConfig.looksLikeClientId('hello'), isFalse);
    });
  });
}
