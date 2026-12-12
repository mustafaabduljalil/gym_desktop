import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores high-sensitivity secrets (SQLCipher AES-256 DB key, Sync Bearer Token,
/// Backup Encryption Key) inside Windows Credential Manager (DPAPI).
/// Secrets are NEVER written to plaintext files on disk.
class SecureVault {
  SecureVault({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _kDbKey = 'dumbbell_sqlcipher_db_key_v1';
  static const _kSyncToken = 'dumbbell_sync_device_token_v1';
  static const _kDeviceUuid = 'dumbbell_sync_device_uuid_v1';
  static const _kBackupKey = 'dumbbell_backup_aes_key_v1';

  Future<String> getOrCreateDatabaseKeyHex() async {
    final existing = await _storage.read(key: _kDbKey);
    if (existing != null && existing.length == 64) {
      return existing;
    }
    final fresh = _generateRandomHex(32);
    await _storage.write(key: _kDbKey, value: fresh);
    return fresh;
  }

  Future<String> getOrCreateBackupKeyHex() async {
    final existing = await _storage.read(key: _kBackupKey);
    if (existing != null && existing.length == 64) {
      return existing;
    }
    final fresh = _generateRandomHex(32);
    await _storage.write(key: _kBackupKey, value: fresh);
    return fresh;
  }

  Future<void> saveSyncCredentials({
    required String deviceUuid,
    required String deviceToken,
  }) async {
    await _storage.write(key: _kDeviceUuid, value: deviceUuid);
    await _storage.write(key: _kSyncToken, value: deviceToken);
  }

  Future<String?> readSyncToken() => _storage.read(key: _kSyncToken);
  Future<String?> readDeviceUuid() => _storage.read(key: _kDeviceUuid);

  Future<void> clearSyncCredentials() async {
    await _storage.delete(key: _kSyncToken);
    await _storage.delete(key: _kDeviceUuid);
  }

  String _generateRandomHex(int byteLength) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
