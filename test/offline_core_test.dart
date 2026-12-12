import 'dart:io';

import 'package:dumbbell_desktop/core/backup/encrypted_backup_engine.dart';
import 'package:dumbbell_desktop/core/database/local_database.dart';
import 'package:dumbbell_desktop/core/security/secure_vault.dart';
import 'package:dumbbell_desktop/core/sync/sync_applier.dart';
import 'package:dumbbell_desktop/features/checkin/checkin_engine.dart';
import 'package:dumbbell_desktop/features/members/gym_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeVault extends SecureVault {
  @override
  Future<String?> readDeviceUuid() async => 'test-device';
  @override
  Future<String?> readSyncToken() async => null;
  @override
  Future<String> getOrCreateDatabaseKeyHex() async => '00' * 32;
  @override
  Future<String> getOrCreateBackupKeyHex() async => '11' * 32;
}

void main() {
  late Directory tmp;
  final db = LocalDatabase.instance;
  final vault = _FakeVault();

  setUpAll(() async {
    sqfliteFfiInit();
    tmp = Directory.systemTemp.createTempSync('dumbbell_test_');
    await db.initialize(
      encryptionKeyHex: '00' * 32,
      overridePath: '${tmp.path}/t.db',
    );
    await db.setState('desktop_mode', 'sync');
  });

  tearDownAll(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  test('quick register is atomic and queues every row in the outbox', () async {
    final repo = GymRepository(db: db, vault: vault);
    final res = await repo.quickRegisterMember(
      fullName: 'Ahmed Ali',
      phone: '01012345678',
      totalPrice: 1000,
      paidNow: 600,
      durationDays: 30,
    );

    final mem = await db.db.query('memberships', where: 'sync_uuid = ?', whereArgs: [res['membership_uuid']]);
    expect((mem.first['remaining_amount'] as num).toDouble(), 400);

    final types = (await db.db.query('sync_outbox', orderBy: 'id'))
        .map((r) => r['entity_type'])
        .toList();
    expect(types, containsAll(['client', 'membership', 'membership_installment', 'transaction']));

    // FTS5 search finds the member
    final found = await repo.searchMembers('Ahmed');
    expect(found, isNotEmpty);
  });

  test('check-in works offline, rejects over the daily limit', () async {
    final engine = CheckInEngine(db: db, vault: vault);
    final member = (await db.db.query('clients', limit: 1)).first;
    final code = member['code'] as String;

    final first = await engine.checkInByInput(code);
    expect(first.verdict, CheckInVerdict.allowedWithDebt); // 400 remaining, inside trial
    await engine.checkInByInput(code);
    final third = await engine.checkInByInput(code);
    expect(third.verdict, CheckInVerdict.limitExceeded);

    final cnt = await db.db.rawQuery('SELECT COUNT(*) c FROM check_ins');
    expect(cnt.first['c'], 2);
  });

  test('applier is idempotent and append-only rows are never overwritten', () async {
    final applier = SyncApplier(db);
    final event = {
      'idempotency_key': 'k-1',
      'entity_type': 'transaction',
      'entity_uuid': 'tx-remote-1',
      'action': 'upsert',
      'origin_node': 'cloud',
      'payload': {
        'sync_uuid': 'tx-remote-1',
        'sync_version': 1,
        'attributes': {
          'amount': 50,
          'type': 'installment',
          'transaction_date': '2026-12-11T10:00:00',
        },
        'foreign_uuids': <String, dynamic>{},
      },
    };

    expect(await applier.applyEvent(event), 'created');
    expect(await applier.applyEvent(event), 'duplicate');

    // Same uuid, different idempotency key, different amount -> must NOT overwrite
    final replay = {...event, 'idempotency_key': 'k-2'};
    (replay['payload'] as Map<String, dynamic>)['attributes'] = {
      'amount': 9999,
      'type': 'installment',
      'transaction_date': '2026-12-11T10:00:00',
    };
    expect(await applier.applyEvent(replay), 'already_exists');

    final row = await db.db.query('transactions', where: 'sync_uuid = ?', whereArgs: ['tx-remote-1']);
    expect((row.first['amount'] as num).toDouble(), 50);
  });

  test('expense recording is atomic with negative ledger entry in outbox', () async {
    final repo = GymRepository(db: db, vault: vault);
    await repo.recordExpense(amount: 250, notes: 'Water & Electricity');

    final expenses = await db.db.query('expenses', where: 'notes = ?', whereArgs: ['Water & Electricity']);
    expect(expenses, hasLength(1));

    final txs = await db.db.query('transactions', where: "type = 'expense'");
    expect(txs, hasLength(1));
    expect((txs.first['amount'] as num).toDouble(), -250);
  });

  test('encrypted backup creates AES-256-GCM archive, detects tampering, and restores safely', () async {
    final backupDir = Directory('${tmp.path}/backups');
    final engine = _TestBackupEngine(db, vault, backupDir);

    final rec = await engine.createBackup(label: 'unit');
    expect(File(rec.path).existsSync(), isTrue);
    expect(await engine.verifyBackup(rec.path), isTrue);

    // Corrupt 1 byte -> verifyBackup MUST fail
    final corrupted = File('${tmp.path}/corrupted.dmb.enc');
    final bytes = File(rec.path).readAsBytesSync();
    bytes[bytes.length - 4] = bytes[bytes.length - 4] ^ 0xFF;
    corrupted.writeAsBytesSync(bytes);
    expect(await engine.verifyBackup(corrupted.path), isFalse);

    // Delete all clients, then restore from clean encrypted backup -> clients return!
    await db.db.delete('clients');
    expect(await db.db.query('clients'), isEmpty);

    final safety = await engine.restoreBackup(rec.path, createSafetyBackup: true);
    expect(safety, isNotNull);
    expect(await db.db.query('clients'), isNotEmpty);
  });
}

class _TestBackupEngine extends EncryptedBackupEngine {
  _TestBackupEngine(super.db, super.vault, this._dir);
  final Directory _dir;

  @override
  Future<Directory> getPrimaryBackupDir() async {
    if (!_dir.existsSync()) _dir.createSync(recursive: true);
    return _dir;
  }
}
