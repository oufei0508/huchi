import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'oauth_support.dart';

/// Minimal RS256 ID-token verification (RFC 7519 / RFC 8017 §8.2.2) against a
/// JWKS document. Pure Dart, no native crypto dependency.
class JwtVerifier {
  static Map<String, Object?> _segment(String part) {
    final normalised = base64Url.normalize(part);
    final obj = jsonDecode(utf8.decode(base64Url.decode(normalised)));
    if (obj is! Map<String, Object?>) throw const FormatException('JWT segment');
    return obj;
  }

  static Uint8List _b64(String s) => base64Url.decode(base64Url.normalize(s));

  static BigInt _toInt(List<int> bytes) =>
      bytes.fold(BigInt.zero, (v, b) => (v << 8) | BigInt.from(b));

  /// Claims of a JWT *without* verifying it. Only for display of our own
  /// already-validated tokens.
  static Map<String, Object?> decodeClaims(String jwt) {
    final parts = jwt.split('.');
    if (parts.length != 3) throw OAuthException('ID token 格式錯誤');
    try {
      return _segment(parts[1]);
    } on FormatException {
      throw OAuthException('ID token 格式錯誤');
    }
  }

  // DigestInfo prefix for SHA-256 (RFC 8017 §9.2 note 1).
  static const _sha256Prefix = [
    0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, //
    0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20,
  ];

  static bool _verifyRs256(String signingInput, Uint8List sig, Map jwk) {
    final n = _toInt(_b64(jwk['n'] as String));
    final e = _toInt(_b64(jwk['e'] as String));
    final k = (n.bitLength + 7) ~/ 8;
    if (k < 256 || sig.length != k) return false; // require >= 2048-bit keys
    final s = _toInt(sig);
    if (s >= n) return false;
    final m = s.modPow(e, n);
    final em = Uint8List(k);
    var v = m;
    for (var i = k - 1; i >= 0; i--) {
      em[i] = (v & BigInt.from(0xff)).toInt();
      v >>= 8;
    }
    final hash = sha256.convert(ascii.encode(signingInput)).bytes;
    final t = [..._sha256Prefix, ...hash];
    final expected = Uint8List(k)
      ..[0] = 0
      ..[1] = 1;
    final padEnd = k - t.length - 1;
    if (padEnd < 10) return false;
    expected.fillRange(2, padEnd, 0xff);
    expected[padEnd] = 0;
    expected.setRange(padEnd + 1, k, t);
    var diff = 0;
    for (var i = 0; i < k; i++) {
      diff |= em[i] ^ expected[i];
    }
    return diff == 0;
  }

  /// Verifies signature, issuer, audience, expiry and nonce. Returns claims.
  static Map<String, Object?> verifyIdToken({
    required String idToken,
    required Map<String, Object?> jwks,
    required String issuer,
    required String audience,
    required String? nonce,
    required DateTime now,
    Duration leeway = const Duration(minutes: 2),
  }) {
    final parts = idToken.split('.');
    if (parts.length != 3) throw OAuthException('ID token 格式錯誤');
    final Map<String, Object?> header, claims;
    final Uint8List sig;
    try {
      header = _segment(parts[0]);
      claims = _segment(parts[1]);
      sig = _b64(parts[2]);
    } on FormatException {
      throw OAuthException('ID token 格式錯誤');
    }
    if (header['alg'] != 'RS256') {
      throw OAuthException('ID token 使用不支援的演算法');
    }
    final keys = (jwks['keys'] as List?)?.whereType<Map>() ?? const <Map>[];
    final kid = header['kid'];
    final candidates = keys.where(
      (k) =>
          k['kty'] == 'RSA' &&
          (kid == null || k['kid'] == kid) &&
          (k['use'] == null || k['use'] == 'sig') &&
          k['n'] is String &&
          k['e'] is String,
    );
    final input = '${parts[0]}.${parts[1]}';
    if (!candidates.any((k) => _verifyRs256(input, sig, k))) {
      throw OAuthException('ID token 簽章驗證失敗');
    }
    if (claims['iss'] != issuer) throw OAuthException('ID token 發行者不符');
    final aud = claims['aud'];
    final audOk = aud is String
        ? aud == audience
        : aud is List && aud.contains(audience);
    if (!audOk) throw OAuthException('ID token 對象不符');
    final exp = claims['exp'];
    if (exp is! num ||
        now.isAfter(
          DateTime.fromMillisecondsSinceEpoch(
            (exp * 1000).toInt(),
            isUtc: true,
          ).add(leeway),
        )) {
      throw OAuthException('ID token 已過期');
    }
    if (nonce != null && claims['nonce'] != nonce) {
      throw OAuthException('ID token nonce 不符');
    }
    if (claims['sub'] is! String || (claims['sub'] as String).isEmpty) {
      throw OAuthException('ID token 缺少帳號識別');
    }
    return claims;
  }
}
