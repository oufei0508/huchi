import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../app/app_info.dart';
import '../../app/app_state.dart';

/// Tells the user when a newer 狐吃 is published on GitHub. It reads the
/// public "latest release" of the project once per app start (and when asked
/// from 「關於」). Nothing about the user or the records is sent, and nothing is
/// downloaded or installed: the button only opens the release page.
class UpdateCheck extends ChangeNotifier {
  UpdateCheck({required this.state, http.Client? client, this.current = AppInfo.version})
    : _http = client ?? http.Client();

  final AppState state;
  final String current;
  final http.Client _http;

  static final Uri api = Uri.https('api.github.com', '/repos/${AppInfo.repository}/releases/latest');

  /// Always this fixed address, never one taken from the response.
  static final Uri releasePage = Uri.https('github.com', '/${AppInfo.repository}/releases/latest');

  /// Newer published version (「1.17.0」), or null.
  String? newer;
  bool checking = false;

  /// Shown on the home page: a newer version the user has not put aside.
  String? get announce => newer == state.settings.skippedUpdate ? null : newer;

  /// The automatic check: silent when offline or switched off.
  Future<void> start() async {
    if (!state.settings.checkUpdates) return;
    await check();
  }

  /// True: a newer version exists. False: up to date. Null: could not tell.
  Future<bool?> check() async {
    if (checking) return null;
    checking = true;
    notifyListeners();
    try {
      final res = await _http
          .get(api, headers: {'User-Agent': 'Huchi', 'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      final tag = parse(j is Map ? j['tag_name'] : null);
      final own = parse(current);
      if (tag == null || own == null) return null;
      newer = compare(tag, own) > 0 ? tag.join('.') : null;
      return newer != null;
    } catch (_) {
      return null; // Offline, blocked or an unexpected answer: try next time.
    } finally {
      checking = false;
      notifyListeners();
    }
  }

  /// Puts [newer] aside; the next version is announced again.
  Future<void> skip() async {
    final v = newer;
    if (v == null) return;
    await state.saveSettings(state.settings.copyWith(skippedUpdate: v));
    notifyListeners();
  }

  /// 「v1.16.0」 or 「1.16.0」 to numbers; anything else (betas) is ignored.
  static List<int>? parse(Object? tag) {
    final m = tag is String ? RegExp(r'^v?(\d{1,4})\.(\d{1,4})\.(\d{1,4})$').firstMatch(tag) : null;
    return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
  }

  static int compare(List<int> a, List<int> b) {
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i].compareTo(b[i]);
    }
    return 0;
  }
}
