import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../core/services/secret_store.dart';
import 'jwt_verifier.dart';
import 'oauth_support.dart';

/// What an AI provider needs from authentication. Keeps providers independent
/// of any particular sign-in mechanism.
abstract interface class AiAuth implements Listenable {
  bool get isSignedIn;
  String? get accountLabel;

  /// A currently valid access token, refreshing if necessary.
  Future<String> accessToken();
}

/// One ChatGPT account this device has registered with: the client id OpenAI
/// issued for it and the verified identity it belongs to. Each account keeps
/// its own record; records are never merged or overwritten by another account.
class ChatGptRegistration {
  const ChatGptRegistration({
    required this.clientId,
    required this.subject,
    this.email,
    this.idToken,
  });

  factory ChatGptRegistration.fromJson(Map<String, Object?> j) =>
      ChatGptRegistration(
        clientId: j['clientId'] as String,
        subject: j['subject'] as String,
        email: j['email'] as String?,
        idToken: j['idToken'] as String?,
      );

  final String clientId;
  final String subject;
  final String? email;

  /// Retained only to send as `id_token_hint`; dropped on sign-out.
  final String? idToken;

  String get label => email ?? subject;

  ChatGptRegistration withoutIdToken() =>
      ChatGptRegistration(clientId: clientId, subject: subject, email: email);

  Map<String, Object?> toJson() => {
    'clientId': clientId,
    'subject': subject,
    'email': email,
    'idToken': idToken,
  };
}

class ChatGptSession {
  ChatGptSession({
    required this.clientId,
    required this.subject,
    required this.email,
    required this.idToken,
    required this.accessToken,
    required this.refreshToken,
    required this.scope,
    required this.expiresAt,
  });

  factory ChatGptSession.fromJson(Map<String, Object?> j) => ChatGptSession(
    clientId: j['clientId'] as String,
    subject: j['subject'] as String,
    email: j['email'] as String?,
    idToken: j['idToken'] as String,
    accessToken: j['accessToken'] as String,
    refreshToken: j['refreshToken'] as String?,
    scope: j['scope'] as String,
    expiresAt: DateTime.parse(j['expiresAt'] as String),
  );

  final String clientId;
  final String subject;
  final String? email;
  final String idToken;
  final String accessToken;
  final String? refreshToken;
  final String scope;
  final DateTime expiresAt;

  Map<String, Object?> toJson() => {
    'clientId': clientId,
    'subject': subject,
    'email': email,
    'idToken': idToken,
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'scope': scope,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
  };
}

/// "Sign in with ChatGPT" for open-source / personal local apps, following
/// OpenAI's published flow (audited against the pages below on 2026-10-06):
///   https://developers.openai.com/siwc/token-sharing-open-source/sign-in
///   https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions
///
/// * first sign-in uses client_id=dynamic_agent_client with agent_name_hint;
///   the callback returns the issued client id, which is saved and reused.
///   Reauthorization uses the issued id and omits agent_name_hint.
/// * ext_agent_host_id is a `urn:uuid:` value chosen once per device
/// * system browser + PKCE S256 + fresh state and nonce per attempt
/// * redirect is always http://127.0.0.1:{port}/auth/callback — only the
///   port varies. The same code runs on Windows and Android.
/// * ID token: RS256 signature against OpenAI's JWKS, issuer, audience,
///   expiry, nonce; a returning account must come back with the same subject
/// * the token response's scope must include chatgpt.tokens.use.direct
/// * id_token_hint is sent only to the authorization endpoint and is not
///   kept after sign-out
///
/// The feature is a preview on OpenAI's side and needs an eligible ChatGPT
/// plan; this class makes no claim that a given account is allowed to use it.
class ChatGptAuth extends ChangeNotifier implements AiAuth {
  ChatGptAuth({
    required this.secrets,
    required this.launchBrowser,
    http.Client? client,
    DateTime Function()? clock,
    this.returnLink,
  }) : _http = client ?? http.Client(),
       _clock = clock ?? DateTime.now;

  final SecretStore secrets;
  final BrowserLauncher launchBrowser;
  final http.Client _http;
  final DateTime Function() _clock;
  final String? returnLink;

  static const issuer = 'https://auth.openai.com';
  static const discoveryUrl = '$issuer/.well-known/openid-configuration';
  static const registrationClientId = 'dynamic_agent_client';
  static const resource = 'https://api.openai.com/v1';
  static const planScope = 'chatgpt.tokens.use.direct';
  static const scopes =
      'openid profile email offline_access resource.invoke $planScope';
  static const callbackPath = '/auth/callback';

  /// The app's name on OpenAI's consent screen; the same on every install.
  static const agentName = 'Shiji Food Diary';

  static const _kSession = 'chatgpt.session';
  static const _kRegistrations = 'chatgpt.registrations';
  static const _kHostId = 'chatgpt.host_id';
  static final _hostIdPattern = RegExp(
    r'^urn:uuid:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  ChatGptSession? _session;
  List<ChatGptRegistration> _registrations = const [];
  Map<String, Object?>? _discovery;
  Future<String>? _refreshing;
  LoopbackReceiver? _pending;

  @override
  bool get isSignedIn => _session != null;
  @override
  String? get accountLabel => _session?.email ?? _session?.subject;
  bool get signInInProgress => _pending != null;

  /// Accounts registered on this device (signed in or not).
  List<ChatGptRegistration> get registrations =>
      List.unmodifiable(_registrations);

  /// Loads saved state from secure storage. No network.
  Future<void> restore() async {
    try {
      final raw = await secrets.read(_kRegistrations);
      if (raw != null) {
        _registrations = [
          for (final r in jsonDecode(raw) as List)
            ChatGptRegistration.fromJson(r as Map<String, Object?>),
        ];
      }
    } catch (_) {
      _registrations = const [];
    }
    final raw = await secrets.read(_kSession);
    if (raw != null) {
      try {
        _session = ChatGptSession.fromJson(
          jsonDecode(raw) as Map<String, Object?>,
        );
      } catch (_) {
        await secrets.delete(_kSession);
      }
    }
    notifyListeners();
  }

  Future<Map<String, Object?>> _discover() async {
    final cached = _discovery;
    if (cached != null) return cached;
    final res = await _http
        .get(Uri.parse(discoveryUrl))
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw OAuthException('無法取得 OpenAI 登入設定（HTTP ${res.statusCode}）');
    }
    final doc = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, Object?>;
    if (doc['issuer'] != issuer) throw OAuthException('OpenAI 登入設定的發行者不符');
    for (final key in [
      'authorization_endpoint',
      'token_endpoint',
      'jwks_uri',
    ]) {
      _endpoint(doc, key);
    }
    return _discovery = doc;
  }

  /// Endpoints must be HTTPS on the issuer's own host.
  static Uri _endpoint(Map<String, Object?> doc, String key) {
    final v = doc[key];
    final uri = v is String ? Uri.tryParse(v) : null;
    if (uri == null || uri.scheme != 'https' || uri.host != 'auth.openai.com') {
      throw OAuthException('OpenAI 登入設定缺少有效的 $key');
    }
    return uri;
  }

  /// Stable per-device host id, chosen before the first sign-in. OpenAI's
  /// authorization endpoint rejects values that are not `urn:uuid:` URNs.
  Future<String> _hostId() async {
    var id = await secrets.read(_kHostId);
    if (id == null || !_hostIdPattern.hasMatch(id)) {
      id = 'urn:uuid:${const Uuid().v4()}';
      await secrets.write(_kHostId, id);
    }
    return id;
  }

  Future<void> _saveRegistrations(List<ChatGptRegistration> next) async {
    _registrations = next;
    await secrets.write(
      _kRegistrations,
      jsonEncode([for (final r in next) r.toJson()]),
    );
  }

  /// Runs the browser sign-in.
  ///
  /// With [account] this reauthorizes that saved registration; without it a
  /// new registration is created (first sign-in, or adding another account).
  Future<void> signIn({ChatGptRegistration? account}) async {
    if (_pending != null) throw OAuthException('已有登入進行中');
    final doc = await _discover();
    final hostId = await _hostId();

    final receiver = await LoopbackReceiver.bind(
      path: callbackPath,
      appName: '狐吃',
      returnLink: returnLink,
    );
    _pending = receiver;
    notifyListeners();
    try {
      final redirect = receiver.redirectUri.toString();
      final pkce = Pkce.generate();
      final state = randomUrlSafe(24), nonce = randomUrlSafe(24);
      final authUrl = _endpoint(doc, 'authorization_endpoint').replace(
        queryParameters: {
          'client_id': account?.clientId ?? registrationClientId,
          // Display name: only on the initial dynamic registration.
          if (account == null) 'agent_name_hint': agentName,
          'ext_agent_host_id': hostId,
          'id_token_hint': ?account?.idToken,
          'response_type': 'code',
          'redirect_uri': redirect,
          'scope': scopes,
          'resource': resource,
          'state': state,
          'nonce': nonce,
          'code_challenge_method': 'S256',
          'code_challenge': pkce.challenge,
        },
      );
      // The listener is already bound before the browser opens.
      final wait = receiver.receive();
      if (!await launchBrowser(authUrl)) {
        await receiver.close();
        wait.ignore();
        throw OAuthException('無法開啟系統瀏覽器');
      }
      final q = await wait;

      if (q['state'] != state) throw OAuthException('登入回應的 state 不符，已中止');
      if (q['error'] != null) {
        if (q['error'] == 'access_denied') throw SignInCancelled('你已取消授權');
        throw OAuthException('OpenAI 回報錯誤：${q['error']}', code: q['error']);
      }
      final code = q['code'];
      if (code == null || code.isEmpty) throw OAuthException('登入回應缺少授權碼');
      final issued = q['client_id'] ?? account?.clientId;
      if (issued == null || issued == registrationClientId) {
        throw OAuthException('註冊未完成：登入回應缺少核發的 client_id');
      }
      if (account != null && issued != account.clientId) {
        throw OAuthException('登入回應的 client_id 與所選帳號的註冊不符，已中止');
      }

      // Phones restrict network access for apps in the background, and the
      // browser is still in front at this point. Exchange the code once the
      // app is back in front (the success page links back to it).
      await untilForeground();
      final Map<String, Object?> tokens;
      try {
        tokens = await _tokenRequest(doc, {
          'grant_type': 'authorization_code',
          'client_id': issued,
          'code': code,
          'code_verifier': pkce.verifier,
          'redirect_uri': redirect,
          'resource': resource,
        });
      } on OAuthException catch (e) {
        if (e.code == 'invalid_grant') {
          throw OAuthException('授權碼已失效，請重新按一次登入');
        }
        rethrow;
      }
      final session = await _sessionFrom(
        doc,
        tokens,
        clientId: issued,
        nonce: nonce,
        previous: null,
      );
      if (account != null && session.subject != account.subject) {
        // Never let one account's sign-in replace another's registration.
        throw OAuthException('登入的帳號與所選帳號不同，未變更任何登入資料。要使用另一個帳號請按「新增其他帳號」。');
      }
      await _save(session);
    } finally {
      _pending = null;
      notifyListeners();
    }
  }

  /// No connection, DNS failure or timeout: worth retrying.
  static bool isNetworkError(Object e) =>
      e is SocketException || e is http.ClientException || e is TimeoutException;

  Future<T> _withNetworkRetry<T>(Future<T> Function() send) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await send();
      } on Exception catch (e) {
        if (!isNetworkError(e) || attempt >= retryDelays.length) rethrow;
        await Future<void>.delayed(retryDelays[attempt]);
        await untilForeground();
      }
    }
  }

  /// Aborts a sign-in that is waiting for the browser.
  Future<void> cancelSignIn() async => _pending?.close();

  /// Waits (at most [max]) until the app is in the foreground. Returns at
  /// once when it already is, or when the platform does not report it.
  Future<void> Function({Duration max}) untilForeground = waitUntilForeground;

  static Future<void> waitUntilForeground({Duration max = const Duration(minutes: 5)}) async {
    final AppLifecycleState? state;
    try {
      state = WidgetsBinding.instance.lifecycleState;
    } on FlutterError {
      return; // No app lifecycle at all (plain Dart, unit tests).
    }
    if (state == null || state == AppLifecycleState.resumed) return;
    final done = Completer<void>();
    final listener = AppLifecycleListener(onResume: () {
      if (!done.isCompleted) done.complete();
    });
    try {
      await done.future.timeout(max, onTimeout: () {});
    } finally {
      listener.dispose();
    }
  }

  /// Pauses between attempts when the network is briefly unavailable.
  List<Duration> retryDelays = const [Duration(seconds: 2), Duration(seconds: 5)];

  Future<Map<String, Object?>> _tokenRequest(
    Map<String, Object?> doc,
    Map<String, String> form,
  ) async {
    final http.Response res;
    try {
      res = await _withNetworkRetry(
        () => _http
            .post(_endpoint(doc, 'token_endpoint'), body: form)
            .timeout(const Duration(seconds: 30)),
      );
    } on Exception catch (e) {
      if (!isNetworkError(e)) rethrow;
      throw OAuthException(
        '連不上 OpenAI（auth.openai.com），登入沒有完成。請確認網路後再按一次登入；'
        '若一直失敗，請到手機的應用程式設定確認狐吃沒有被限制背景數據或省電。',
      );
    }
    Map<String, Object?> body = const {};
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, Object?>;
    } catch (_) {}
    if (res.statusCode != 200) {
      final err = body['error'];
      // Never surface the raw response: it could echo credentials.
      throw OAuthException(
        '權杖交換失敗（HTTP ${res.statusCode}${err is String ? '，$err' : ''}）',
        code: err is String ? err : null,
      );
    }
    return body;
  }

  /// Builds a session from a token response. [previous] is the session being
  /// refreshed; null for a fresh authorization-code exchange.
  Future<ChatGptSession> _sessionFrom(
    Map<String, Object?> doc,
    Map<String, Object?> tokens, {
    required String clientId,
    required String? nonce,
    required ChatGptSession? previous,
  }) async {
    final access = tokens['access_token'];
    if (access is! String || access.isEmpty) {
      throw OAuthException('回應缺少 access token');
    }
    final idToken = tokens['id_token'] as String? ?? previous?.idToken;
    if (idToken == null) throw OAuthException('回應缺少 ID token');
    String subject;
    String? email;
    if (tokens['id_token'] is String) {
      final jwksRes = await _http
          .get(_endpoint(doc, 'jwks_uri'))
          .timeout(const Duration(seconds: 20));
      if (jwksRes.statusCode != 200) throw OAuthException('無法取得 OpenAI 簽章金鑰');
      final claims = JwtVerifier.verifyIdToken(
        idToken: idToken,
        jwks: jsonDecode(utf8.decode(jwksRes.bodyBytes)) as Map<String, Object?>,
        issuer: issuer,
        audience: clientId,
        nonce: nonce,
        now: _clock(),
      );
      subject = claims['sub'] as String;
      email = claims['email'] as String?;
      if (previous != null && subject != previous.subject) {
        throw OAuthException('更新後的帳號識別不符，請重新登入');
      }
    } else {
      subject = previous!.subject;
      email = previous.email;
    }
    // Plan usage is decided by the *token response's* granted scopes; a valid
    // ID token alone does not authorize it. A refresh that omits scope keeps
    // the scope it was granted before.
    final scope = tokens['scope'] as String? ?? previous?.scope ?? '';
    if (!scope.split(' ').contains(planScope)) {
      throw OAuthException(
        '此帳號未授予使用 ChatGPT 方案額度的權限（$planScope）。請確認方案資格後重新登入。',
      );
    }
    final expiresIn = tokens['expires_in'];
    return ChatGptSession(
      clientId: clientId,
      subject: subject,
      email: email,
      idToken: idToken,
      accessToken: access,
      refreshToken: tokens['refresh_token'] as String? ?? previous?.refreshToken,
      scope: scope,
      expiresAt: _clock().toUtc().add(
        Duration(seconds: expiresIn is num ? expiresIn.toInt() : 3600),
      ),
    );
  }

  /// Stores the session and this account's registration together.
  Future<void> _save(ChatGptSession s) async {
    _session = s;
    await secrets.write(_kSession, jsonEncode(s.toJson()));
    await _saveRegistrations([
      // One record per verified account; other accounts are left untouched.
      for (final r in _registrations)
        if (r.subject != s.subject) r,
      ChatGptRegistration(
        clientId: s.clientId,
        subject: s.subject,
        email: s.email,
        idToken: s.idToken,
      ),
    ]);
    notifyListeners();
  }

  @override
  Future<String> accessToken() {
    final s = _session;
    if (s == null) throw OAuthException('尚未登入 ChatGPT');
    if (s.expiresAt.difference(_clock().toUtc()) > const Duration(seconds: 90)) {
      return Future.value(s.accessToken);
    }
    // Refresh tokens rotate, so concurrent callers must share one request.
    return _refreshing ??= _refresh(s).whenComplete(() => _refreshing = null);
  }

  Future<String> _refresh(ChatGptSession s) async {
    final rt = s.refreshToken;
    if (rt == null) {
      await _clearSession();
      throw OAuthException('登入已過期，請重新登入 ChatGPT');
    }
    final doc = await _discover();
    final Map<String, Object?> tokens;
    try {
      tokens = await _tokenRequest(doc, {
        'grant_type': 'refresh_token',
        'client_id': s.clientId,
        'refresh_token': rt,
        'resource': resource,
      });
    } on OAuthException catch (e) {
      if (e.code == 'invalid_grant') {
        await _clearSession();
        throw OAuthException('登入已失效或被撤銷，請重新登入 ChatGPT');
      }
      rethrow;
    }
    final next = await _sessionFrom(
      doc,
      tokens,
      clientId: s.clientId,
      nonce: null,
      previous: s,
    );
    await _save(next);
    return next.accessToken;
  }

  Future<void> _clearSession() async {
    _session = null;
    await secrets.delete(_kSession);
    notifyListeners();
  }

  /// Revokes the refresh token remotely (best effort) and removes local
  /// tokens. Returns false when revocation could not be confirmed, so the UI
  /// can point the user to ChatGPT's own settings.
  ///
  /// The account's registration (issued client id) and the host id are kept
  /// so the next sign-in reuses them; its ID token is dropped, because
  /// id_token_hint must not be sent after signing out.
  Future<bool> signOut() async {
    final s = _session;
    var revoked = false;
    if (s?.refreshToken != null) {
      try {
        final doc = await _discover();
        final res = await _http
            .post(
              _endpoint(doc, 'revocation_endpoint'),
              body: {
                'token': s!.refreshToken!,
                'token_type_hint': 'refresh_token',
                'client_id': s.clientId,
              },
            )
            .timeout(const Duration(seconds: 20));
        revoked = res.statusCode == 200;
      } catch (_) {}
    }
    if (s != null) {
      await _saveRegistrations([
        for (final r in _registrations)
          r.subject == s.subject ? r.withoutIdToken() : r,
      ]);
    }
    await _clearSession();
    return revoked;
  }

  /// Removes a saved account from this device. It does not delete the
  /// registration on OpenAI's side; that is managed in ChatGPT's settings.
  Future<void> forget(ChatGptRegistration account) async {
    if (_session?.subject == account.subject) await signOut();
    await _saveRegistrations([
      for (final r in _registrations)
        if (r.subject != account.subject) r,
    ]);
    notifyListeners();
  }
}
