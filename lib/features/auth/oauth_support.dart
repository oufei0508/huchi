import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Shared pieces of the native-app OAuth flows (RFC 8252 + PKCE, RFC 7636).
/// Sign-in always happens in the system browser: no WebView, no passwords,
/// no cookies ever reach this app.

class OAuthException implements Exception {
  OAuthException(this.message, {this.code});
  final String message;
  final String? code;
  @override
  String toString() => message;
}

class SignInCancelled extends OAuthException {
  SignInCancelled([super.message = '已取消登入']);
}

String randomUrlSafe([int bytes = 32]) {
  final r = Random.secure();
  return base64Url
      .encode(List<int>.generate(bytes, (_) => r.nextInt(256)))
      .replaceAll('=', '');
}

class Pkce {
  Pkce._(this.verifier, this.challenge);

  factory Pkce.generate() => Pkce.fromVerifier(randomUrlSafe(48));

  factory Pkce.fromVerifier(String verifier) => Pkce._(
    verifier,
    base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', ''),
  );

  final String verifier;

  /// base64url(SHA-256(verifier)) without padding — method S256.
  final String challenge;
}

typedef BrowserLauncher = Future<bool> Function(Uri url);

/// One-shot HTTP listener on 127.0.0.1 with an OS-assigned port.
class LoopbackReceiver {
  LoopbackReceiver._(this._server, this.path, this.appName, this.returnLink);

  final HttpServer _server;
  final String path;
  final String appName;

  /// Optional deep link shown on the result page so Android users can jump
  /// back to the app. It carries no OAuth data.
  final String? returnLink;

  static Future<LoopbackReceiver> bind({
    required String path,
    required String appName,
    String? returnLink,
  }) async => LoopbackReceiver._(
    await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    path,
    appName,
    returnLink,
  );

  int get port => _server.port;
  Uri get redirectUri => Uri.parse('http://127.0.0.1:$port$path');

  /// Waits for the first request to [path] and returns its query parameters.
  /// Other paths (favicon etc.) get 404 and are ignored.
  Future<Map<String, String>> receive({
    Duration timeout = const Duration(minutes: 5),
  }) async {
    final done = Completer<Map<String, String>>();
    final sub = _server.listen((req) async {
      if (req.method != 'GET' || req.uri.path != path || done.isCompleted) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      final q = req.uri.queryParameters;
      final ok = q['error'] == null && q['code'] != null;
      req.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.html
        ..headers.set('Cache-Control', 'no-store')
        ..headers.set('Referrer-Policy', 'no-referrer')
        ..write(_page(ok));
      await req.response.close();
      done.complete(q);
    }, onDone: () {
      // Server closed before a callback arrived: the attempt was cancelled.
      if (!done.isCompleted) done.completeError(SignInCancelled());
    });
    try {
      return await done.future.timeout(
        timeout,
        onTimeout: () => throw OAuthException('登入逾時（5 分鐘），請重新登入'),
      );
    } finally {
      await sub.cancel();
      await close();
    }
  }

  Future<void> close() => _server.close(force: true);

  String _page(bool ok) {
    final title = ok ? '登入完成' : '登入未完成';
    final body = !ok
        ? '請回到 $appName 再試一次。'
        : returnLink == null
        ? '可以關閉這個分頁，回到 $appName。'
        // Phones: the app finishes signing in once it is back in front.
        : '請按下方按鈕回到 $appName，完成登入。';
    final link = returnLink == null
        ? ''
        : '<p><a class="b" href="$returnLink">返回 $appName</a></p>';
    return '<!doctype html><html lang="zh-Hant"><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        '<title>$appName</title><style>body{font-family:system-ui,sans-serif;'
        'display:grid;place-items:center;min-height:90vh;margin:0;'
        'background:#f6f1ea;color:#2b2622;text-align:center}'
        '.b{display:inline-block;padding:12px 22px;border-radius:999px;'
        'background:#c8553d;color:#fff;text-decoration:none}</style>'
        '<main><h1>$title</h1><p>$body</p>$link</main></html>';
  }
}
