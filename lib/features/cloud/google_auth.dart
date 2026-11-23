import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../../core/services/secret_store.dart';
import '../auth/jwt_verifier.dart';
import '../auth/oauth_support.dart';

/// The only Drive permission requested: this app's own hidden data folder.
const driveAppDataScope = 'https://www.googleapis.com/auth/drive.appdata';

/// OAuth client settings from the user's own Google Cloud project. Stored in
/// secure storage only; never in SQLite or a backup.
class GoogleOAuthConfig {
  const GoogleOAuthConfig({
    this.desktopClientId = '',
    this.desktopClientSecret = '',
    this.webClientId = '',
  });

  factory GoogleOAuthConfig.fromJson(Map<String, Object?> j) =>
      GoogleOAuthConfig(
        desktopClientId: j['desktopClientId'] as String? ?? '',
        desktopClientSecret: j['desktopClientSecret'] as String? ?? '',
        webClientId: j['webClientId'] as String? ?? '',
      );

  /// Reads the JSON downloaded from Google Cloud for a "Desktop app" client.
  factory GoogleOAuthConfig.fromDesktopClientFile(String text) {
    final Object? j;
    try {
      j = jsonDecode(text);
    } on FormatException {
      throw OAuthException('檔案不是有效的 JSON');
    }
    final installed = j is Map ? j['installed'] : null;
    if (installed is! Map) {
      throw OAuthException('這不是「電腦版應用程式」類型的 OAuth 用戶端 JSON（缺少 installed）');
    }
    final id = installed['client_id'], secret = installed['client_secret'];
    if (id is! String || secret is! String || id.isEmpty || secret.isEmpty) {
      throw OAuthException('JSON 缺少 client_id 或 client_secret');
    }
    return GoogleOAuthConfig(desktopClientId: id, desktopClientSecret: secret);
  }

  final String desktopClientId;
  final String desktopClientSecret;

  /// Android: the *Web application* client id used as serverClientId.
  final String webClientId;

  /// The app owner's own OAuth clients, compiled in from
  /// tool/google_oauth.local.json (--dart-define-from-file). Empty in builds
  /// made without that file; users can then still enter their own.
  static const builtIn = GoogleOAuthConfig(
    desktopClientId: String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID'),
    desktopClientSecret: String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET'),
    webClientId: String.fromEnvironment('GOOGLE_WEB_CLIENT_ID'),
  );

  bool get isEmpty =>
      desktopClientId.isEmpty && desktopClientSecret.isEmpty && webClientId.isEmpty;

  static final _idPattern = RegExp(r'^[0-9]+-[0-9a-z]+\.apps\.googleusercontent\.com$');
  static bool looksLikeClientId(String v) => _idPattern.hasMatch(v.trim());

  Map<String, Object?> toJson() => {
    'desktopClientId': desktopClientId,
    'desktopClientSecret': desktopClientSecret,
    'webClientId': webClientId,
  };
}

abstract class GoogleAuth extends ChangeNotifier {
  GoogleAuth(this.secrets);

  final SecretStore secrets;
  static const _kConfig = 'google.config';

  GoogleOAuthConfig config = GoogleOAuthConfig.builtIn;

  /// True when this build carries its own OAuth clients for this platform,
  /// so the user never has to enter any.
  bool get hasBuiltInConfig;
  String? accountEmail;

  bool get isSignedIn => accountEmail != null;
  bool get isConfigured;

  /// Loads config and remembered account from secure storage. No network.
  @mustCallSuper
  Future<void> restore() async {
    final raw = await secrets.read(_kConfig);
    if (raw != null) {
      try {
        final saved = GoogleOAuthConfig.fromJson(
          jsonDecode(raw) as Map<String, Object?>,
        );
        if (!saved.isEmpty) config = saved;
      } catch (_) {}
    }
    // A build with its own clients always uses them.
    if (hasBuiltInConfig) config = GoogleOAuthConfig.builtIn;
    notifyListeners();
  }

  Future<void> saveConfig(GoogleOAuthConfig next) async {
    config = next;
    await secrets.write(_kConfig, jsonEncode(next.toJson()));
    notifyListeners();
  }

  Future<void> signIn();
  Future<String> accessToken({bool forceRefresh = false});
  Future<void> signOut();
}

/// Windows (and other desktops): installed-app flow in the system browser
/// with a random-port loopback redirect, PKCE S256 and state.
class DesktopGoogleAuth extends GoogleAuth {
  DesktopGoogleAuth(
    super.secrets, {
    required this.launchBrowser,
    http.Client? client,
    DateTime Function()? clock,
  }) : _http = client ?? http.Client(),
       _clock = clock ?? DateTime.now;

  final BrowserLauncher launchBrowser;
  final http.Client _http;
  final DateTime Function() _clock;

  static final authEndpoint = Uri.parse(
    'https://accounts.google.com/o/oauth2/v2/auth',
  );
  static final tokenEndpoint = Uri.parse('https://oauth2.googleapis.com/token');
  static final revokeEndpoint = Uri.parse('https://oauth2.googleapis.com/revoke');
  static const scopes = 'openid email $driveAppDataScope';
  static const _kTokens = 'google.desktop_tokens';

  String? _access, _refresh;
  DateTime? _expiresAt;
  Future<String>? _refreshing;
  LoopbackReceiver? _pending;

  @override
  bool get isConfigured =>
      config.desktopClientId.isNotEmpty && config.desktopClientSecret.isNotEmpty;

  @override
  bool get hasBuiltInConfig =>
      GoogleOAuthConfig.builtIn.desktopClientId.isNotEmpty &&
      GoogleOAuthConfig.builtIn.desktopClientSecret.isNotEmpty;

  @override
  Future<void> restore() async {
    final raw = await secrets.read(_kTokens);
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, Object?>;
        _refresh = j['refreshToken'] as String?;
        accountEmail = j['email'] as String?;
      } catch (_) {}
    }
    await super.restore();
  }

  @override
  Future<void> saveConfig(GoogleOAuthConfig next) async {
    final changed = next.desktopClientId != config.desktopClientId;
    await super.saveConfig(next);
    if (changed && isSignedIn) await _clear(); // tokens belong to the old client
  }

  @override
  Future<void> signIn() async {
    if (!isConfigured) throw OAuthException('請先完成 Google 雲端設定');
    if (_pending != null) throw OAuthException('已有登入進行中');
    final receiver = await LoopbackReceiver.bind(path: '/', appName: '狐吃');
    _pending = receiver;
    try {
      final redirect = receiver.redirectUri.toString();
      final pkce = Pkce.generate();
      final state = randomUrlSafe(24);
      final wait = receiver.receive();
      final url = authEndpoint.replace(
        queryParameters: {
          'client_id': config.desktopClientId,
          'redirect_uri': redirect,
          'response_type': 'code',
          'scope': scopes,
          'state': state,
          'code_challenge': pkce.challenge,
          'code_challenge_method': 'S256',
          'access_type': 'offline',
          'prompt': 'consent',
        },
      );
      if (!await launchBrowser(url)) {
        await receiver.close();
        wait.ignore();
        throw OAuthException('無法開啟系統瀏覽器');
      }
      final q = await wait;
      if (q['state'] != state) throw OAuthException('登入回應的 state 不符，已中止');
      if (q['error'] != null) {
        if (q['error'] == 'access_denied') throw SignInCancelled('你已取消授權');
        throw OAuthException('Google 回報錯誤：${q['error']}');
      }
      final code = q['code'];
      if (code == null || code.isEmpty) throw OAuthException('登入回應缺少授權碼');
      final t = await _token({
        'grant_type': 'authorization_code',
        'code': code,
        'code_verifier': pkce.verifier,
        'redirect_uri': redirect,
      });
      final granted = (t['scope'] as String? ?? '').split(' ');
      if (!granted.contains(driveAppDataScope)) {
        throw OAuthException('未授予 Google Drive 應用程式資料權限，請重新登入並勾選該權限');
      }
      final refresh = t['refresh_token'];
      if (refresh is! String) throw OAuthException('Google 未回傳 refresh token');
      String? email;
      final idToken = t['id_token'];
      if (idToken is String) {
        // Received directly from Google's token endpoint over TLS.
        email = JwtVerifier.decodeClaims(idToken)['email'] as String?;
      }
      _apply(t);
      _refresh = refresh;
      accountEmail = email ?? 'Google 帳號';
      await secrets.write(
        _kTokens,
        jsonEncode({'refreshToken': _refresh, 'email': accountEmail}),
      );
    } finally {
      _pending = null;
      notifyListeners();
    }
  }

  void _apply(Map<String, Object?> t) {
    final access = t['access_token'];
    if (access is! String) throw OAuthException('Google 未回傳 access token');
    _access = access;
    final exp = t['expires_in'];
    _expiresAt = _clock().add(Duration(seconds: exp is num ? exp.toInt() : 3600));
  }

  Future<Map<String, Object?>> _token(Map<String, String> form) async {
    final res = await _http
        .post(
          tokenEndpoint,
          body: {
            ...form,
            'client_id': config.desktopClientId,
            'client_secret': config.desktopClientSecret,
          },
        )
        .timeout(const Duration(seconds: 30));
    Map<String, Object?> body = const {};
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, Object?>;
    } catch (_) {}
    if (res.statusCode != 200) {
      final err = body['error'];
      // The raw body is never shown: it may echo secrets.
      throw OAuthException(
        'Google 權杖請求失敗（HTTP ${res.statusCode}${err is String ? '，$err' : ''}）',
        code: err is String ? err : null,
      );
    }
    return body;
  }

  @override
  Future<String> accessToken({bool forceRefresh = false}) {
    if (_refresh == null) throw OAuthException('尚未登入 Google');
    final exp = _expiresAt;
    if (!forceRefresh &&
        _access != null &&
        exp != null &&
        exp.difference(_clock()) > const Duration(seconds: 60)) {
      return Future.value(_access!);
    }
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<String> _doRefresh() async {
    try {
      _apply(
        await _token({'grant_type': 'refresh_token', 'refresh_token': _refresh!}),
      );
    } on OAuthException catch (e) {
      if (e.code == 'invalid_grant') {
        await _clear();
        throw OAuthException('Google 授權已過期或被撤銷，請重新登入');
      }
      rethrow;
    }
    return _access!;
  }

  Future<void> _clear() async {
    _access = _refresh = null;
    _expiresAt = null;
    accountEmail = null;
    await secrets.delete(_kTokens);
    notifyListeners();
  }

  @override
  Future<void> signOut() async {
    final token = _refresh;
    if (token != null) {
      try {
        await _http
            .post(revokeEndpoint, body: {'token': token})
            .timeout(const Duration(seconds: 15));
      } catch (_) {}
    }
    await _clear();
  }
}

/// Android: Google's native sign-in / authorization through the Flutter
/// team's google_sign_in plugin (Credential Manager + Play services).
class AndroidGoogleAuth extends GoogleAuth {
  AndroidGoogleAuth(super.secrets);

  static const _kEmail = 'google.android_email';
  static const _scopes = [driveAppDataScope];

  String? _initializedFor;
  GoogleSignInAccount? _account;
  String? _lastToken;

  @override
  bool get isConfigured => config.webClientId.isNotEmpty;

  @override
  bool get hasBuiltInConfig => GoogleOAuthConfig.builtIn.webClientId.isNotEmpty;

  @override
  Future<void> restore() async {
    accountEmail = await secrets.read(_kEmail);
    await super.restore();
  }

  /// The SDK can be initialised only once per process.
  Future<void> _init() async {
    if (!isConfigured) throw OAuthException('請先在 Google 雲端設定填入 Web Client ID');
    if (_initializedFor == config.webClientId) return;
    if (_initializedFor != null) {
      throw OAuthException('Web Client ID 已變更，請完全關閉 App 後重新開啟再登入');
    }
    await GoogleSignIn.instance.initialize(serverClientId: config.webClientId);
    _initializedFor = config.webClientId;
  }

  OAuthException _wrap(GoogleSignInException e) => switch (e.code) {
    GoogleSignInExceptionCode.canceled => SignInCancelled(
      '登入已取消。若未出現帳號選擇畫面，請檢查套件名稱、APK 簽章 SHA-1 與 Web Client ID 是否屬於同一專案',
    ),
    _ => OAuthException('Google 登入失敗：${e.code.name}'),
  };

  @override
  Future<void> signIn() async {
    await _init();
    try {
      final account = await GoogleSignIn.instance.authenticate(
        scopeHint: _scopes,
      );
      final authz = await account.authorizationClient.authorizeScopes(_scopes);
      _account = account;
      _lastToken = authz.accessToken;
      accountEmail = account.email;
      await secrets.write(_kEmail, account.email);
      notifyListeners();
    } on GoogleSignInException catch (e) {
      throw _wrap(e);
    }
  }

  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    if (!isSignedIn) throw OAuthException('尚未登入 Google');
    await _init();
    try {
      var account = _account;
      if (account == null) {
        final attempt = GoogleSignIn.instance.attemptLightweightAuthentication();
        account = attempt == null ? null : await attempt;
        if (account == null) {
          throw OAuthException('需要重新登入 Google');
        }
        _account = account;
      }
      final client = account.authorizationClient;
      if (forceRefresh && _lastToken != null) {
        await client.clearAuthorizationToken(accessToken: _lastToken!);
      }
      final authz =
          await client.authorizationForScopes(_scopes) ??
          await client.authorizeScopes(_scopes);
      return _lastToken = authz.accessToken;
    } on GoogleSignInException catch (e) {
      throw _wrap(e);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      if (_initializedFor != null) await GoogleSignIn.instance.signOut();
    } catch (_) {}
    _account = null;
    _lastToken = null;
    accountEmail = null;
    await secrets.delete(_kEmail);
    notifyListeners();
  }
}
