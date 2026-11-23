import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shiji/core/services/secret_store.dart';
import 'package:shiji/features/ai/ai_provider.dart';
import 'package:shiji/features/ai/chatgpt_provider.dart';
import 'package:shiji/features/auth/chatgpt_auth.dart';
import 'package:shiji/features/auth/jwt_verifier.dart';
import 'package:shiji/features/auth/oauth_support.dart';

import 'support/helpers.dart';

const _discovery = {
  'issuer': 'https://auth.openai.com',
  'authorization_endpoint': 'https://auth.openai.com/api/accounts/authorize',
  'token_endpoint': 'https://auth.openai.com/api/accounts/oauth/token',
  'revocation_endpoint': 'https://auth.openai.com/api/accounts/oauth/revoke',
  'jwks_uri': 'https://auth.openai.com/.well-known/jwks.json',
};

/// Stand-in for auth.openai.com. The "browser" is a plain HTTP GET to the
/// app's loopback redirect, exactly what a real browser would do.
class FakeOpenAi {
  FakeOpenAi({required this.now});

  final DateTime Function() now;
  final List<Map<String, String>> tokenForms = [];
  final List<Map<String, String>> revocations = [];
  Uri? lastAuthUrl;
  String subject = 'user-abc';
  String issuedClient = 'oaiapp_issued123';
  String grantedScope = ChatGptAuth.scopes;
  String? callbackError;
  String? overrideState;
  String? refreshError;
  int refreshCount = 0;
  bool tamperSignature = false;

  /// Token requests that fail as if DNS / the connection were down.
  int tokenNetworkFailures = 0;

  String idToken(String clientId, String? nonce) {
    final jwt = signTestJwt({
      'iss': ChatGptAuth.issuer,
      'aud': clientId,
      'sub': subject,
      'email': 'me@example.com',
      'nonce': ?nonce,
      'exp': now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000,
    });
    if (!tamperSignature) return jwt;
    final last = jwt.codeUnitAt(jwt.length - 1);
    return jwt.substring(0, jwt.length - 1) + (last == 0x41 ? 'B' : 'A');
  }

  Future<bool> browser(Uri url) async {
    lastAuthUrl = url;
    final q = url.queryParameters;
    final redirect = Uri.parse(q['redirect_uri']!);
    final cb = redirect.replace(
      queryParameters: {
        'state': overrideState ?? q['state']!,
        if (callbackError != null)
          'error': callbackError!
        else ...{'code': 'auth-code-1', 'client_id': issuedClient, 'scope': grantedScope},
      },
    );
    // Deliver the callback after signIn starts waiting.
    unawaited(() async {
      final client = HttpClient();
      final res = await (await client.getUrl(cb)).close();
      await res.drain<void>();
      client.close();
    }());
    return true;
  }

  http.Client get client => MockClient((req) async {
    final path = req.url.path;
    if (path.endsWith('openid-configuration')) {
      return http.Response(jsonEncode(_discovery), 200);
    }
    if (path.endsWith('jwks.json')) return http.Response(jsonEncode(testJwks()), 200);
    if (path.endsWith('/oauth/revoke')) {
      revocations.add(req.bodyFields);
      return http.Response('', 200);
    }
    if (path.endsWith('/oauth/token')) {
      if (tokenNetworkFailures > 0) {
        tokenNetworkFailures--;
        throw const SocketException("Failed host lookup: 'auth.openai.com'");
      }
      final f = req.bodyFields;
      tokenForms.add(f);
      if (f['grant_type'] == 'refresh_token') {
        refreshCount++;
        if (refreshError != null) {
          return http.Response(jsonEncode({'error': refreshError}), 400);
        }
        return http.Response(
          jsonEncode({
            'access_token': 'access-$refreshCount-refreshed',
            'refresh_token': 'refresh-rotated-$refreshCount',
            'expires_in': 3600,
            'scope': grantedScope,
          }),
          200,
        );
      }
      final nonce = lastAuthUrl!.queryParameters['nonce'];
      return http.Response(
        jsonEncode({
          'access_token': 'access-initial',
          'refresh_token': 'refresh-initial',
          'id_token': idToken(f['client_id']!, nonce),
          'token_type': 'Bearer',
          'expires_in': 3600,
          'scope': grantedScope,
        }),
        200,
      );
    }
    return http.Response('not found', 404);
  });
}

class _FixedAuth extends ChangeNotifierStub implements AiAuth {
  @override
  bool get isSignedIn => true;
  @override
  String? get accountLabel => 'me';
  @override
  Future<String> accessToken() async => 'tok';
}

class ChangeNotifierStub {
  void addListener(void Function() l) {}
  void removeListener(void Function() l) {}
}

http.StreamedResponse _sse(List<String> events, {int status = 200}) =>
    http.StreamedResponse(
      Stream.fromIterable(events.map((e) => utf8.encode('$e\n\n'))),
      status,
    );

String _ev(String type, Map<String, Object?> data) =>
    'event: $type\ndata: ${jsonEncode({'type': type, ...data})}';

void main() {
  var now = DateTime.utc(2026, 10, 6, 4);
  DateTime clock() => now;
  setUp(() => now = DateTime.utc(2026, 10, 6, 4));

  group('PKCE / JWT', () {
    test('S256 challenge matches RFC 7636 appendix B', () {
      final p = Pkce.fromVerifier('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk');
      expect(p.challenge, 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
      final g = Pkce.generate();
      expect(g.verifier.length, greaterThanOrEqualTo(43));
      expect(g.verifier, isNot(Pkce.generate().verifier));
    });

    test('ID token: signature, issuer, audience, expiry and nonce', () {
      Map<String, Object?> claims({String aud = 'client', int? exp, String nonce = 'n1'}) => {
        'iss': 'https://auth.openai.com',
        'aud': aud,
        'sub': 'u1',
        'nonce': nonce,
        'exp': exp ?? now.add(const Duration(minutes: 10)).millisecondsSinceEpoch ~/ 1000,
      };
      Map<String, Object?> verify(String jwt, {String nonce = 'n1'}) =>
          JwtVerifier.verifyIdToken(
            idToken: jwt,
            jwks: testJwks(),
            issuer: 'https://auth.openai.com',
            audience: 'client',
            nonce: nonce,
            now: now,
          );
      expect(verify(signTestJwt(claims()))['sub'], 'u1');
      final good = signTestJwt(claims());
      final parts = good.split('.');
      final forgedPayload = base64Url
          .encode(utf8.encode(jsonEncode(claims()..['sub'] = 'attacker')))
          .replaceAll('=', '');
      expect(() => verify('${parts[0]}.$forgedPayload.${parts[2]}'), throwsA(isA<OAuthException>()));
      expect(() => verify(signTestJwt(claims(aud: 'other'))), throwsA(isA<OAuthException>()));
      expect(() => verify(signTestJwt(claims()), nonce: 'n2'), throwsA(isA<OAuthException>()));
      expect(
        () => verify(signTestJwt(claims(exp: now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000))),
        throwsA(isA<OAuthException>()),
      );
      expect(() => verify(signTestJwt(claims(), kid: 'unknown')), throwsA(isA<OAuthException>()));
      // alg=none must never be accepted
      final none = '${base64Url.encode(utf8.encode('{"alg":"none"}')).replaceAll('=', '')}.${parts[1]}.';
      expect(() => verify(none), throwsA(isA<OAuthException>()));
    });
  });

  group('Sign in with ChatGPT', () {
    late MemorySecretStore secrets;
    late FakeOpenAi server;
    ChatGptAuth auth() => ChatGptAuth(
      secrets: secrets,
      launchBrowser: server.browser,
      client: server.client,
      clock: clock,
    );

    setUp(() {
      secrets = MemorySecretStore();
      server = FakeOpenAi(now: clock);
    });

    test('first sign-in registers dynamically and follows the documented flow', () async {
      final a = auth();
      await a.signIn();
      expect(a.isSignedIn, isTrue);
      expect(a.accountLabel, 'me@example.com');

      final q = server.lastAuthUrl!.queryParameters;
      expect(server.lastAuthUrl!.host, 'auth.openai.com');
      expect(q['client_id'], 'dynamic_agent_client');
      expect(q['response_type'], 'code');
      expect(q['code_challenge_method'], 'S256');
      expect(q['resource'], 'https://api.openai.com/v1');
      expect(q['scope'], contains('chatgpt.tokens.use.direct'));
      expect(q['scope'], contains('offline_access'));
      expect(q['agent_name_hint'], 'Shiji Food Diary');
      // The live endpoint rejects host ids that are not urn:uuid URNs.
      expect(q['ext_agent_host_id'], matches('^urn:uuid:[0-9a-f-]{36}\$'));
      expect(q.containsKey('id_token_hint'), isFalse);
      expect(q['redirect_uri'], matches(r'^http://127\.0\.0\.1:\d+/auth/callback$'));

      final form = server.tokenForms.single;
      expect(form['grant_type'], 'authorization_code');
      expect(form['client_id'], 'oaiapp_issued123', reason: 'issued id, not the entrypoint');
      expect(form['redirect_uri'], q['redirect_uri']);
      expect(form['resource'], 'https://api.openai.com/v1');
      expect(Pkce.fromVerifier(form['code_verifier']!).challenge, q['code_challenge']);
      expect(form.containsKey('client_secret'), isFalse);

      expect(await a.accessToken(), 'access-initial');
      // Tokens live only in the secret store.
      expect(secrets.values['chatgpt.session'], contains('refresh-initial'));
    });

    test('reauthorization reuses the issued client; hints follow the documented rules', () async {
      await auth().signIn();
      final hostId = server.lastAuthUrl!.queryParameters['ext_agent_host_id'];
      final b = auth();
      await b.restore();
      expect(b.isSignedIn, isTrue);
      expect(b.registrations.single.clientId, 'oaiapp_issued123');
      await b.signOut();
      expect(server.revocations.single['token'], 'refresh-initial');
      expect(server.revocations.single['token_type_hint'], 'refresh_token');
      expect(server.revocations.single['client_id'], 'oaiapp_issued123');
      expect(b.isSignedIn, isFalse);
      expect(secrets.values.containsKey('chatgpt.session'), isFalse);
      expect(b.registrations.single.idToken, isNull, reason: 'no hint kept after sign-out');

      await b.signIn(account: b.registrations.single);
      var q = server.lastAuthUrl!.queryParameters;
      expect(q['client_id'], 'oaiapp_issued123');
      expect(q['ext_agent_host_id'], hostId, reason: 'stable per device');
      expect(q.containsKey('agent_name_hint'), isFalse, reason: 'only on first registration');
      expect(q.containsKey('id_token_hint'), isFalse, reason: 'omitted after signing out');
      expect(server.tokenForms.last['client_id'], 'oaiapp_issued123');

      // Session lost without signing out (refresh rejected): the retained ID
      // token is offered as id_token_hint on the next sign-in.
      now = now.add(const Duration(hours: 2));
      server.refreshError = 'invalid_grant';
      await expectLater(b.accessToken(), throwsA(isA<OAuthException>()));
      expect(b.isSignedIn, isFalse);
      server.refreshError = null;
      await b.signIn(account: b.registrations.single);
      q = server.lastAuthUrl!.queryParameters;
      expect(q['id_token_hint'], isNotEmpty);
      expect(q.containsKey('agent_name_hint'), isFalse);
      expect(b.isSignedIn, isTrue);
    });

    test('accounts keep separate registrations and are never mixed', () async {
      final a = auth();
      await a.signIn();
      await a.signOut();
      final first = a.registrations.single;

      // The browser comes back as a different person on the first account's
      // registration: refuse, and leave that registration alone.
      server.subject = 'someone-else';
      await expectLater(a.signIn(account: first), throwsA(isA<OAuthException>()));
      expect(a.isSignedIn, isFalse);
      expect(a.registrations.single.subject, 'user-abc');

      // A callback carrying another client id is rejected before any exchange.
      final exchanges = server.tokenForms.length;
      server
        ..subject = 'user-abc'
        ..issuedClient = 'oaiapp_unexpected';
      await expectLater(a.signIn(account: first), throwsA(isA<OAuthException>()));
      expect(server.tokenForms.length, exchanges);

      // Adding the second account is a fresh dynamic registration.
      server
        ..subject = 'someone-else'
        ..issuedClient = 'oaiapp_second';
      await a.signIn();
      expect(server.lastAuthUrl!.queryParameters['client_id'], 'dynamic_agent_client');
      expect(a.isSignedIn, isTrue);
      expect(
        {for (final r in a.registrations) r.subject: r.clientId},
        {'user-abc': 'oaiapp_issued123', 'someone-else': 'oaiapp_second'},
      );

      // Forgetting the active account signs out and keeps the other one.
      await a.forget(a.registrations.firstWhere((r) => r.subject == 'someone-else'));
      expect(a.isSignedIn, isFalse);
      expect(a.registrations.single.subject, 'user-abc');
    });

    test('a callback without an issued client id leaves registration incomplete', () async {
      server.issuedClient = 'dynamic_agent_client';
      final a = auth();
      await expectLater(a.signIn(), throwsA(isA<OAuthException>()));
      expect(server.tokenForms, isEmpty);
      expect(a.registrations, isEmpty);
    });

    test('wrong state, denial, bad signature and missing plan scope all fail closed', () async {
      server.overrideState = 'forged';
      await expectLater(auth().signIn(), throwsA(isA<OAuthException>()));
      expect(server.tokenForms, isEmpty, reason: 'no code exchange after bad state');

      server
        ..overrideState = null
        ..callbackError = 'access_denied';
      await expectLater(auth().signIn(), throwsA(isA<SignInCancelled>()));
      expect(server.tokenForms, isEmpty);

      server
        ..callbackError = null
        ..tamperSignature = true;
      final a = auth();
      await expectLater(a.signIn(), throwsA(isA<OAuthException>()));
      expect(a.isSignedIn, isFalse);

      server
        ..tamperSignature = false
        ..grantedScope = 'openid profile email offline_access';
      final b = auth();
      await expectLater(b.signIn(), throwsA(isA<OAuthException>()));
      expect(b.isSignedIn, isFalse);
      expect(secrets.values.containsKey('chatgpt.session'), isFalse);
    });

    test('phone: the code is exchanged only once the app is back in front, with retries', () async {
      final a = auth()..retryDelays = const [Duration.zero, Duration.zero];
      final order = <String>[];
      a.untilForeground = ({Duration max = Duration.zero}) async {
        order.add('foreground (token requests so far: ${server.tokenForms.length})');
      };
      server.tokenNetworkFailures = 2; // e.g. background network blocked, DNS failing
      await a.signIn();
      expect(a.isSignedIn, isTrue);
      expect(order.first, 'foreground (token requests so far: 0)');
      expect(server.tokenForms, hasLength(1), reason: 'third attempt got through');
    });

    test('sign-in that cannot reach OpenAI explains it in plain words', () async {
      final a = auth()..retryDelays = const [Duration.zero, Duration.zero];
      server.tokenNetworkFailures = 99;
      await expectLater(
        a.signIn(),
        throwsA(isA<OAuthException>().having((e) => e.message, 'message', contains('連不上 OpenAI'))),
      );
      expect(a.isSignedIn, isFalse);
      expect(secrets.values.containsKey('chatgpt.session'), isFalse);
    });

    test('expired access token refreshes once for concurrent callers and rotates', () async {
      final a = auth();
      await a.signIn();
      now = now.add(const Duration(minutes: 59, seconds: 30));
      final tokens = await Future.wait([a.accessToken(), a.accessToken(), a.accessToken()]);
      expect(tokens.toSet(), {'access-1-refreshed'});
      expect(server.refreshCount, 1);
      final form = server.tokenForms.last;
      expect(form['refresh_token'], 'refresh-initial');
      expect(form['client_id'], 'oaiapp_issued123');
      expect(form['resource'], 'https://api.openai.com/v1');
      expect(secrets.values['chatgpt.session'], contains('refresh-rotated-1'));
      expect(await a.accessToken(), 'access-1-refreshed');
      expect(server.refreshCount, 1);
    });

    test('invalid_grant on refresh clears the local session', () async {
      final a = auth();
      await a.signIn();
      now = now.add(const Duration(hours: 2));
      server.refreshError = 'invalid_grant';
      await expectLater(a.accessToken(), throwsA(isA<OAuthException>()));
      expect(a.isSignedIn, isFalse);
      expect(secrets.values.containsKey('chatgpt.session'), isFalse);
    });

    test('cancelling a pending sign-in stops waiting', () async {
      final a = ChatGptAuth(
        secrets: secrets,
        launchBrowser: (_) async => true, // browser never calls back
        client: server.client,
        clock: clock,
      );
      final pending = a.signIn();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(a.signInInProgress, isTrue);
      await a.cancelSignIn();
      await expectLater(pending, throwsA(isA<SignInCancelled>()));
      expect(a.signInInProgress, isFalse);
    });
  });

  group('SSE + Responses provider', () {
    test('SSE parser handles split chunks, comments and multi-line data', () async {
      final raw = 'event: a\ndata: {"x":1}\n\n: keep-alive\n\ndata: l1\ndata: l2\n\nevent: b\ndata: tail';
      final bytes = utf8.encode(raw);
      final chunks = [bytes.sublist(0, 7), bytes.sublist(7, 30), bytes.sublist(30)];
      final events = await parseSse(Stream.fromIterable(chunks)).toList();
      expect(events.map((e) => (e.event, e.data)), [('a', '{"x":1}'), ('', 'l1\nl2'), ('b', 'tail')]);
    });

    test('model list shows only listed models and uses the bearer token', () async {
      late http.BaseRequest seen;
      final p = ChatGptProvider(
        _FixedAuth(),
        client: MockClient((req) async {
          seen = req;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'models': [
                  {'slug': 'model-a', 'display_name': '模型 A', 'visibility': 'list'},
                  {'slug': 'hidden', 'display_name': 'Hidden', 'visibility': 'hide'},
                  {'slug': 'model-b', 'visibility': 'list'},
                ],
              }),
            ),
            200,
          );
        }),
      );
      final models = await p.listModels();
      expect(models.map((m) => (m.slug, m.displayName)), [('model-a', '模型 A'), ('model-b', 'model-b')]);
      expect(seen.url.toString(), 'https://api.openai.com/v1/models');
      expect(seen.headers['Authorization'], 'Bearer tok');

      final classic = ChatGptProvider(
        _FixedAuth(),
        client: MockClient(
          (_) async => http.Response('{"object":"list","data":[{"id":"m-x"}]}', 200),
        ),
      );
      expect((await classic.listModels()).single.slug, 'm-x');
      final broken = ChatGptProvider(
        _FixedAuth(),
        client: MockClient((_) async => http.Response('{"ok":true}', 200)),
      );
      await expectLater(broken.listModels(), throwsA(isA<AiException>()));
    });

    ChatGptProvider streaming(List<String> events, {void Function(http.Request)? onRequest, int status = 200}) =>
        ChatGptProvider(
          _FixedAuth(),
          client: _StreamClient((req) {
            onRequest?.call(req);
            return _sse(events, status: status);
          }),
        );

    const foodJson =
        '{"items":[{"name":"雞腿便當","amount":1,"unit":"份","calories":820,"protein":35,"fat":30,"carbs":98}],"notes":"依常見份量"}';

    test('chat: streams the reply as it arrives, sends the prompt and photos', () async {
      late Map<String, Object?> body;
      final p = streaming(
        [
          _ev('response.output_text.delta', {'delta': '雞腿約 '}),
          _ev('response.output_text.delta', {'delta': '250 kcal'}),
          _ev('response.completed', {}),
        ],
        onRequest: (r) => body = jsonDecode(r.body) as Map<String, Object?>,
      );
      final seen = <String>[];
      final prompt = AiPrompts.chatPrompt(
        today: '熱量 已吃 800 kcal／目標 2000 kcal（還剩 1200 kcal）',
        turns: const [ChatTurn(fromUser: true, text: '鹹水雞雞腿多少熱量？', photoCount: 1)],
      );
      final r = await p.chat(
        model: 'model-a',
        prompt: prompt,
        images: [AiImage(utf8.encode('jpeg'), 'image/jpeg')],
        onText: seen.add,
      );
      expect(r, '雞腿約 250 kcal');
      expect(seen, ['雞腿約 ', '雞腿約 250 kcal']);
      final content = ((body['input'] as List).single as Map)['content'] as List;
      final text = (content[0] as Map)['text'] as String;
      expect(text, contains('小狐狸'));
      expect(text, contains('還剩 1200 kcal'));
      expect(text, contains('老大（附 1 張照片）：鹹水雞雞腿多少熱量？'));
      expect(text, contains('不評論使用者的身材'));
      expect((content[1] as Map)['type'], 'input_image');
    });

    test('food analysis: request shape and result only after response.completed', () async {
      late Map<String, Object?> body;
      final p = streaming(
        [
          _ev('response.created', {}),
          _ev('response.output_text.delta', {'delta': foodJson.substring(0, 40)}),
          _ev('response.output_text.delta', {'delta': foodJson.substring(40)}),
          _ev('response.completed', {}),
        ],
        onRequest: (r) => body = jsonDecode(r.body) as Map<String, Object?>,
      );
      final r = await p.analyzeFood(
        model: 'model-a',
        description: '雞腿便當',
        images: [
          AiImage(utf8.encode('fakejpeg'), 'image/jpeg'),
          AiImage(utf8.encode('fakepng'), 'image/png'),
        ],
      );
      expect(r.items.single.name, '雞腿便當');
      expect(r.items.single.calories, 820);
      expect(r.notes, '依常見份量');

      expect(body['model'], 'model-a');
      expect(body['store'], false);
      expect(body['stream'], true);
      final input = body['input'] as List;
      expect(input, hasLength(1));
      final content = (input.single as Map)['content'] as List;
      expect((content[0] as Map)['type'], 'input_text');
      expect((content[1] as Map)['type'], 'input_image');
      expect((content[1] as Map)['image_url'], startsWith('data:image/jpeg;base64,'));
      expect((content[2] as Map)['image_url'], startsWith('data:image/png;base64,'));
      expect((content[0] as Map)['text'], contains('共 2 張照片'), reason: 'tells the model not to count a dish twice');
      // Fields the preview forbids must be absent.
      for (final k in ['temperature', 'max_output_tokens', 'metadata', 'user', 'top_p']) {
        expect(body.containsKey(k), isFalse, reason: k);
      }
    });

    test('a stream that ends without response.completed is a failure', () async {
      final p = streaming([_ev('response.output_text.delta', {'delta': foodJson})]);
      await expectLater(
        p.analyzeFood(model: 'm', description: 'x'),
        throwsA(isA<AiException>()),
      );
    });

    test('failed / incomplete / quota errors surface as errors', () async {
      await expectLater(
        streaming([
          _ev('response.failed', {
            'response': {
              'error': {'code': 'subscription_sharing_usage_limit_exceeded', 'message': 'x'},
            },
          }),
        ]).analyzeFood(model: 'm', description: 'x'),
        throwsA(isA<AiException>().having((e) => e.message, 'message', contains('額度'))),
      );
      await expectLater(
        streaming([_ev('response.incomplete', {})]).analyzeFood(model: 'm', description: 'x'),
        throwsA(isA<AiException>()),
      );
      await expectLater(
        streaming(
          ['{"error":{"code":"subscription_sharing_usage_unavailable"}}'],
          status: 429,
        ).analyzeFood(model: 'm', description: 'x'),
        throwsA(isA<AiException>()),
      );
      await expectLater(
        streaming([]).analyzeFood(model: '', description: 'x'),
        throwsA(isA<AiException>()),
        reason: 'no model chosen',
      );
      await expectLater(
        streaming([]).analyzeFood(model: 'm'),
        throwsA(isA<AiException>()),
        reason: 'nothing to analyse',
      );
    });

    test('parsing tolerates code fences and rejects impossible values', () {
      final r = AiParsing.food('```json\n$foodJson\n```');
      expect(r.items.single.unit, '份');
      expect(
        () => AiParsing.food('{"items":[{"name":"x","calories":-5,"protein":1,"fat":1,"carbs":1}],"notes":""}'),
        throwsA(isA<AiException>()),
      );
      expect(() => AiParsing.food('抱歉，我看不出來'), throwsA(isA<AiException>()));
      expect(() => AiParsing.food('{"items":[],"notes":"不是食物"}'), throwsA(isA<AiException>()));

      final b = AiParsing.bodyReport('{"weightKg":70.4,"bodyFatPct":null,"notes":"只有體重"}');
      expect(b.weightKg, 70.4);
      expect(b.bodyFatPct, isNull, reason: 'missing value is not invented');
      expect(
        () => AiParsing.bodyReport('{"weightKg":null,"bodyFatPct":null,"notes":"不是報告"}'),
        throwsA(isA<AiException>()),
      );
      expect(AiParsing.bodyReport('{"weightKg":70,"bodyFatPct":150}').bodyFatPct, isNull);
    });
  });
}

class _StreamClient extends http.BaseClient {
  _StreamClient(this.handler);
  final http.StreamedResponse Function(http.Request) handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      handler(request as http.Request);
}
