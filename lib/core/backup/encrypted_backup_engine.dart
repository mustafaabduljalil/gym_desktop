import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:dumbbell_desktop/core/database/local_database.dart';
import 'package:dumbbell_desktop/core/security/secure_vault.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

class BackupRecord {
  const BackupRecord({
    required this.filename,
    required this.path,
    required this.createdAt,
    required this.sizeBytes,
    required this.sha256,
    required this.secondaryCopied,
  });

  final String filename;
  final String path;
  final String createdAt;
  final int sizeBytes;
  final String sha256;
  final bool secondaryCopied;
}

/// Zero-Downtime AES-256-GCM Encrypted Backup & Safe Restore Engine.
/// - Uses SQLite `VACUUM INTO` for a hot, consistent snapshot without locking reception.
/// - Encrypts with AES-256-GCM + verifies SHA-256 checksum on every restore.
/// - Mirrors encrypted backups automatically to a secondary path (USB / D:\ / OneDrive).
class EncryptedBackupEngine {
  EncryptedBackupEngine(this._db, this._vault);

  final LocalDatabase _db;
  final SecureVault _vault;
  final AesGcm _aesGcm = AesGcm.with256bits();
  static const List<int> _magic = [0x44, 0x4D, 0x42, 0x42, 0x4B, 0x30, 0x31, 0x00]; // DMBBK01\0

  Future<Directory> getPrimaryBackupDir() async {
    final root = await _db.getDataRootDirectory();
    final dir = Directory(p.join(root.path, 'backups'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<BackupRecord> createBackup({String label = 'auto'}) async {
    final primaryDir = await getPrimaryBackupDir();
    final ts = DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now());
    final safeLabel = label.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final baseName = 'dumbbell_${safeLabel.isEmpty ? 'auto' : safeLabel}_$ts';

    final tmpSnapPath = p.join(primaryDir.path, '$baseName.tmp.db');
    final finalPath = p.join(primaryDir.path, '$baseName.dmb.enc');

    try {
      // Hot consistent snapshot in WAL mode (zero downtime!)
      await _db.db.execute("VACUUM INTO '${tmpSnapPath.replaceAll("'", "''")}';");

      final snapBytes = await File(tmpSnapPath).readAsBytes();
      final archive = Archive()
        ..addFile(ArchiveFile('dumbbell.db', snapBytes.length, snapBytes));
      final zipBytes = ZipEncoder().encode(archive)!;

      // Encrypt with AES-256-GCM using DPAPI-protected 256-bit key
      final keyHex = await _vault.getOrCreateBackupKeyHex();
      final secretKey = SecretKey(_hexToBytes(keyHex));
      final nonce = _aesGcm.newNonce();
      final box = await _aesGcm.encrypt(
        zipBytes,
        secretKey: secretKey,
        nonce: nonce,
        aad: _magic,
      );

      final encryptedBytes = <int>[
        ..._magic,
        ...nonce,
        ...box.mac.bytes,
        ...box.cipherText,
      ];

      await File(finalPath).writeAsBytes(encryptedBytes, flush: true);
      final sha = crypto.sha256.convert(encryptedBytes).toString();
      final nowIso = DateTime.now().toUtc().toIso8601String();

      // Mirror to secondary path (USB / D:\ / Google Drive) if configured
      var secondaryCopied = false;
      final secondaryPath = (await _db.getState('backup_secondary_path'))?.trim() ?? '';
      if (secondaryPath.isNotEmpty) {
        try {
          final secDir = Directory(secondaryPath);
          if (!secDir.existsSync()) secDir.createSync(recursive: true);
          final secFile = File(p.join(secDir.path, p.basename(finalPath)));
          await File(finalPath).copy(secFile.path);
          final secHash = crypto.sha256.convert(await secFile.readAsBytes()).toString();
          secondaryCopied = secHash == sha;
        } catch (_) {
          // Never fail primary backup if USB drive is temporarily unplugged
        }
      }

      final meta = {
        'filename': p.basename(finalPath),
        'created_at': nowIso,
        'size_bytes': encryptedBytes.length,
        'sha256': sha,
        'secondary_copied': secondaryCopied,
      };
      await File('$finalPath.meta.json').writeAsString(jsonEncode(meta), flush: true);

      await _db.setState('last_backup_at', nowIso);
      await _pruneOldBackups(primaryDir, keepDays: 14);

      return BackupRecord(
        filename: p.basename(finalPath),
        path: finalPath,
        createdAt: nowIso,
        sizeBytes: encryptedBytes.length,
        sha256: sha,
        secondaryCopied: secondaryCopied,
      );
    } finally {
      final tmp = File(tmpSnapPath);
      if (tmp.existsSync()) tmp.deleteSync();
    }
  }

  Future<bool> verifyBackup(String encryptedPath) async {
    final file = File(encryptedPath);
    if (!file.existsSync()) return false;
    try {
      final bytes = await file.readAsBytes();
      final metaFile = File('$encryptedPath.meta.json');
      if (metaFile.existsSync()) {
        final meta = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
        final expectedSha = meta['sha256'] as String?;
        if (expectedSha != null && crypto.sha256.convert(bytes).toString() != expectedSha) {
          return false;
        }
      }
      await _decryptBytes(bytes);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Safely restores an encrypted `.dmb.enc` backup:
  /// 1. Verifies SHA-256 + AES-256-GCM integrity first.
  /// 2. Creates a pre-restore safety backup so the operation is always reversible.
  /// 3. Replaces the live DB cleanly and re-opens SQLCipher.
  Future<BackupRecord?> restoreBackup(
    String encryptedPath, {
    bool createSafetyBackup = true,
  }) async {
    final isValid = await verifyBackup(encryptedPath);
    if (!isValid) {
      throw StateError('فشل التحقق من سلامة النسخة الاحتياطية (تالف أو معدل).');
    }

    BackupRecord? safetyBackup;
    if (createSafetyBackup) {
      safetyBackup = await createBackup(label: 'pre_restore');
    }

    final bytes = await File(encryptedPath).readAsBytes();
    final zipBytes = await _decryptBytes(bytes);
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final dbEntry = archive.findFile('dumbbell.db');
    if (dbEntry == null) {
      throw StateError('ملف النسخة لا يحتوي على قاعدة البيانات.');
    }

    final liveDbPath = _db.dbPath;
    final keyHex = await _vault.getOrCreateDatabaseKeyHex();

    await _db.close();
    try {
      for (final suffix in ['', '-wal', '-shm']) {
        final f = File('$liveDbPath$suffix');
        if (f.existsSync()) f.deleteSync();
      }
      await File(liveDbPath).writeAsBytes(dbEntry.content as List<int>, flush: true);
    } finally {
      await _db.initialize(encryptionKeyHex: keyHex, overridePath: liveDbPath);
    }

    _db.notifyTablesChanged({'clients', 'memberships', 'transactions', 'check_ins', 'expenses', 'sync_state'});
    return safetyBackup;
  }

  Future<List<BackupRecord>> listBackups() async {
    final dir = await getPrimaryBackupDir();
    final records = <BackupRecord>[];

    for (final entity in dir.listSync()) {
      if (entity is! File || !entity.path.endsWith('.dmb.enc')) continue;
      final metaFile = File('${entity.path}.meta.json');
      Map<String, dynamic> meta = {};
      if (metaFile.existsSync()) {
        try {
          meta = jsonDecode(metaFile.readAsStringSync()) as Map<String, dynamic>;
        } catch (_) {}
      }
      records.add(BackupRecord(
        filename: p.basename(entity.path),
        path: entity.path,
        createdAt: (meta['created_at'] as String?) ??
            entity.lastModifiedSync().toUtc().toIso8601String(),
        sizeBytes: entity.lengthSync(),
        sha256: (meta['sha256'] as String?) ?? '',
        secondaryCopied: (meta['secondary_copied'] as bool?) ?? false,
      ));
    }

    records.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return records;
  }

  Future<List<int>> _decryptBytes(List<int> raw) async {
    if (raw.length < 36) throw StateError('Corrupt backup file');
    final header = raw.sublist(0, 8);
    for (var i = 0; i < 8; i++) {
      if (header[i] != _magic[i]) throw StateError('Invalid backup header');
    }
    final nonce = raw.sublist(8, 20);
    final mac = Mac(raw.sublist(20, 36));
    final cipherText = raw.sublist(36);

    final keyHex = await _vault.getOrCreateBackupKeyHex();
    return _aesGcm.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: mac),
      secretKey: SecretKey(_hexToBytes(keyHex)),
      aad: _magic,
    );
  }

  Future<void> _pruneOldBackups(Directory dir, {required int keepDays}) async {
    final cutoff = DateTime.now().subtract(Duration(days: keepDays));
    for (final entity in dir.listSync()) {
      if (entity is File &&
          entity.path.endsWith('.dmb.enc') &&
          entity.lastModifiedSync().isBefore(cutoff)) {
        entity.deleteSync();
        final meta = File('${entity.path}.meta.json');
        if (meta.existsSync()) meta.deleteSync();
      }
    }
  }

  List<int> _hexToBytes(String hex) {
    final out = <int>[];
    for (var i = 0; i < hex.length; i += 2) {
      out.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    return out;
  }
}
