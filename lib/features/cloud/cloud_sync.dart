import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../../app/app_state.dart';
import '../../core/services/backup_service.dart';
import '../auth/oauth_support.dart';
import 'drive_backup_repository.dart';
import 'google_auth.dart';

/// Automatic Google Drive backup.
///
/// When enabled and signed in, every change to the records schedules an
/// upload (after [debounce], so a burst of edits becomes one backup); the app
/// going to the background uploads right away. Nothing is uploaded when the
/// content is the same as the last successful upload. Only the newest [keep]
/// backups are kept in Drive. A failure is remembered and shown until the
/// next success; the user can retry.
class CloudSync extends ChangeNotifier {
  CloudSync({
    required this.state,
    required this.auth,
    required this.repo,
    this.debounce = const Duration(seconds: 20),
    this.keep = 10,
    String? device,
    DateTime Function()? clock,
  }) : device = device ?? (Platform.isAndroid ? 'Android' : Platform.operatingSystem),
       _clock = clock ?? DateTime.now;

  final AppState state;
  final GoogleAuth auth;
  final CloudBackupRepository repo;
  final Duration debounce;
  final int keep;
  final String device;
  final DateTime Function() _clock;

  static const _key = 'google.autoSync';

  bool enabled = false;
  bool syncing = false;
  DateTime? lastSuccess;
  String? lastError;
  String? _lastFingerprint;

  Timer? _timer;
  bool _again = false;
  AppLifecycleListener? _lifecycle;

  bool get pending => _timer?.isActive ?? false;

  /// Loads the saved switch and starts listening for changes.
  Future<void> restore() async {
    try {
      final raw = await auth.secrets.read(_key);
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, Object?>;
        enabled = j['enabled'] == true;
        final t = j['lastSuccess'];
        lastSuccess = t is String ? DateTime.tryParse(t) : null;
        final f = j['fingerprint'];
        _lastFingerprint = f is String ? f : null;
      }
    } catch (_) {}
    state.addListener(_onDataChanged);
    try {
      _lifecycle = AppLifecycleListener(onHide: flush);
    } on FlutterError {
      // No app lifecycle (plain Dart tests).
    }
    notifyListeners();
  }

  Future<void> _save() => auth.secrets.write(
    _key,
    jsonEncode({
      'enabled': enabled,
      'lastSuccess': lastSuccess?.toUtc().toIso8601String(),
      'fingerprint': _lastFingerprint,
    }),
  );

  void _onDataChanged() {
    if (!enabled || !auth.isSignedIn) return;
    _timer?.cancel();
    _timer = Timer(debounce, () => syncNow());
  }

  /// Uploads now if a change is waiting (used when the app is hidden).
  Future<void> flush() async {
    if (!pending) return;
    _timer?.cancel();
    await syncNow();
  }

  Future<void> setEnabled(bool on) async {
    enabled = on;
    lastError = null;
    if (!on) _timer?.cancel();
    await _save();
    notifyListeners();
    if (on) await syncNow();
  }

  /// Uploads a backup unless nothing changed since the last one ([force]
  /// uploads anyway). Returns true when Drive is up to date afterwards.
  Future<bool> syncNow({bool force = false}) async {
    if (!auth.isSignedIn) {
      lastError = '尚未登入 Google';
      notifyListeners();
      return false;
    }
    if (syncing) {
      _again = true;
      return false;
    }
    syncing = true;
    notifyListeners();
    try {
      final fingerprint = await state.backup.contentFingerprint();
      if (!force && fingerprint == _lastFingerprint) {
        lastError = null;
        return true;
      }
      final bytes = await state.backup.exportBytes();
      await repo.upload(bytes, device: device);
      _lastFingerprint = fingerprint;
      lastSuccess = _clock().toUtc();
      lastError = null;
      await _prune();
      await _save();
      return true;
    } catch (e) {
      lastError = describe(e);
      return false;
    } finally {
      syncing = false;
      notifyListeners();
      if (_again) {
        _again = false;
        _onDataChanged();
      }
    }
  }

  /// Keeps the newest [keep] backups; failures here never fail the sync.
  Future<void> _prune() async {
    try {
      final all = await repo.list(); // newest first
      for (final old in all.skip(keep)) {
        await repo.delete(old);
      }
    } catch (_) {}
  }

  static String describe(Object e) => switch (e) {
    OAuthException(:final message) => message,
    CloudException(:final message) => message,
    BackupException(:final message) => message,
    SocketException() || http.ClientException() || TimeoutException() =>
      '無法連線到 Google，請檢查網路',
    _ => '同步失敗：$e',
  };

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    state.removeListener(_onDataChanged);
    super.dispose();
  }
}
