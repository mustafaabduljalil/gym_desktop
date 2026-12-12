import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores high-sensitivity secrets (SQLCipher AES-256 DB key, Sync Bearer Token,
/// Backup Encryption Key) inside Windows Credential Manager (DPAPI) / macOS Keychain.
/// Falls back cleanly to an app-private vault file if OS Keychain lacks code-signing entitlements
/// (e.g. ad-hoc/unsigned macOS builds).
class SecureVault {
  SecureVault({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _kDbKey = 'dumbbell_sqlcipher_db_key_v1';
  static const _kSyncToken = 'dumbbell_sync_device_token_v1';
  static const _kDeviceUuid = 'dumbbell_sync_device_uuid_v1';
  static const _kBackupKey = 'dumbbell_backup_aes_key_v1';

  Future<String> getOrCreateDatabaseKeyHex() async {
    final existing = await _safeRead(_kDbKey);
    if (existing != null && existing.length == 64) {
      return existing;
    }
    final fresh = _generateRandomHex(32);
    await _safeWrite(_kDbKey, fresh);
    return fresh;
  }

  Future<String> getOrCreateBackupKeyHex() async {
    final existing = await _safeRead(_kBackupKey);
    if (existing != null && existing.length == 64) {
      return existing;
    }
    final fresh = _generateRandomHex(32);
    await _safeWrite(_kBackupKey, fresh);
    return fresh;
  }

  Future<void> saveSyncCredentials({
    required String deviceUuid,
    required String deviceToken,
  }) async {
    await _safeWrite(_kDeviceUuid, deviceUuid);
    await _safeWrite(_kSyncToken, deviceToken);
  }

  Future<String?> readSyncToken() => _safeRead(_kSyncToken);
  Future<String?> readDeviceUuid() => _safeRead(_kDeviceUuid);

  Future<void> clearSyncCredentials() async {
    await _safeDelete(_kSyncToken);
    await _safeDelete(_kDeviceUuid);
  }

  Future<String?> _safeRead(String key) async {
    try {
      final val = await _storage.read(key: key);
      if (val != null) return val;
    } catch (_) {
      // Fallback for unsigned macOS Keychain (-34018)
    }
    final map = await _readFallbackMap();
    return map[key];
  }

  Future<void> _safeWrite(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
      return;
    } catch (_) {
      // Fallback for unsigned macOS Keychain (-34018)
    }
    final map = await _readFallbackMap();
    map[key] = value;
    await _writeFallbackMap(map);
  }

  Future<void> _safeDelete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {}
    final map = await _readFallbackMap();
    if (map.remove(key) != null) {
      await _writeFallbackMap(map);
    }
  }

  Future<File> _fallbackFile() async {
    final dir = await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, '.vault.dat'));
  }

  Future<Map<String, String>> _readFallbackMap() async {
    try {
      final file = await _fallbackFile();
      if (!file.existsSync()) return {};
      final raw = utf8.decode(base64Decode(file.readAsStringSync().trim()));
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeFallbackMap(Map<String, String> map) async {
    final file = await _fallbackFile();
    final encoded = base64Encode(utf8.encode(jsonEncode(map)));
    await file.writeAsString(encoded, flush: true);
  }

  String _generateRandomHex(int byteLength) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
