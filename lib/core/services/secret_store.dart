import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where credentials live. Tokens, client secrets and OAuth settings go here
/// and nowhere else: not SQLite, not JSON backups, not logs.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Android: Keystore-backed encrypted storage. Windows: AES-GCM files in this
/// app's own support directory with the key held by Credential Manager.
/// iOS (reserved): Keychain.
class PlatformSecretStore implements SecretStore {
  PlatformSecretStore({this.prefix = 'shiji_claude.'});

  /// Keys become file names on Windows, so only [a-z0-9._] is used.
  final String prefix;

  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: '$prefix$key');

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: '$prefix$key', value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: '$prefix$key');
}

class MemorySecretStore implements SecretStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}
