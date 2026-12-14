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
    final secondBlocked = await engine.checkInByInput(code);
    expect(secondBlocked.verdict, CheckInVerdict.limitExceeded); // default daily_checkin_limit = 1

    final cnt1 = await db.db.rawQuery('SELECT COUNT(*) c FROM check_ins');
    expect(cnt1.first['c'], 1);

    // Raise branch limit to 2 and verify 2nd check-in succeeds while 3rd is blocked
    final repo = GymRepository(db: db, vault: vault);
    final membershipRow = (await db.db.query('memberships', limit: 1)).first;
    final rawBranch = (membershipRow['branch_uuid'] ?? '').toString();
    final bUuid = rawBranch.isNotEmpty ? rawBranch : 'branch-1';
    await repo.saveBranch(uuid: bUuid, name: 'Main Branch', dailyCheckinLimit: 2);
    final secondAllowed = await engine.checkInByInput(code);
    expect(secondAllowed.verdict, CheckInVerdict.allowedWithDebt);
    final thirdBlocked = await engine.checkInByInput(code);
    expect(thirdBlocked.verdict, CheckInVerdict.limitExceeded);

    final cnt2 = await db.db.rawQuery('SELECT COUNT(*) c FROM check_ins');
    expect(cnt2.first['c'], 2);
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

  test('web-parity registration supports plan, trainer, type, payment method, and balance collection', () async {
    final repo = GymRepository(db: db, vault: vault);
    await db.db.insert('users', {
      'sync_uuid': 'tr-uuid-1',
      'sync_version': 1,
      'name': 'Captain Ali',
      'role_names': '["coach"]',
      'is_active': 1,
    });
    await db.db.insert('membership_plans', {
      'sync_uuid': 'pl-uuid-1',
      'sync_version': 1,
      'name': '3 Months VIP',
      'duration_days': 90,
      'price': 2400,
      'is_active': 1,
    });

    final trainers = await repo.listTrainers();
    expect(trainers.any((t) => t['sync_uuid'] == 'tr-uuid-1'), isTrue);

    final reg = await repo.quickRegisterMember(
      fullName: 'Sara Hassan',
      phone: '01099887766',
      totalPrice: 2400,
      paidNow: 1000,
      durationDays: 90,
      planUuid: 'pl-uuid-1',
      trainerUuid: 'tr-uuid-1',
      membershipType: 'female',
      forceInstallment: true,
      dueDateIso: '2026-12-31',
      paymentMethod: 2,
      checkInImmediately: true,
    );

    final memUuid = reg['membership_uuid'].toString();
    final mem = (await db.db.query('memberships', where: 'sync_uuid = ?', whereArgs: [memUuid])).first;
    expect(mem['trainer_uuid'], 'tr-uuid-1');
    expect(mem['membership_plan_uuid'], 'pl-uuid-1');
    expect(mem['membership_type'], 'female');
    expect(mem['payment_method'], 2);
    expect((mem['remaining_amount'] as num).toDouble(), 1400);

    final checkIns = await db.db.query('check_ins', where: 'membership_uuid = ?', whereArgs: [memUuid]);
    expect(checkIns, hasLength(1));

    final collected = await repo.collectBalance(
      membershipUuid: memUuid,
      amount: 1400,
      paymentMethod: 3,
    );
    expect((collected['remaining'] as num).toDouble(), 0.0);

    final memAfter = (await db.db.query('memberships', where: 'sync_uuid = ?', whereArgs: [memUuid])).first;
    expect((memAfter['remaining_amount'] as num).toDouble(), 0.0);
    expect(memAfter['is_installment'], 0);

    final inst = (await db.db.query('membership_installments', where: 'membership_uuid = ?', whereArgs: [memUuid])).first;
    expect(inst['status'], 'paid');
  });

  test('Phase 1 CRUD: category, plan, freeze, invitation, lead, expense category work offline & enqueue outbox', () async {
    final repo = GymRepository(db: db, vault: vault);

    await repo.saveCategory(name: 'VIP Gold');
    final cats = await repo.listCategories();
    expect(cats.any((c) => c['name'] == 'VIP Gold'), isTrue);
    final catUuid = cats.firstWhere((c) => c['name'] == 'VIP Gold')['sync_uuid'].toString();

    await repo.savePlan(
      name: 'Annual VIP',
      durationDays: 365,
      price: 6000,
      categoryUuid: catUuid,
      invitationLimit: 2,
    );
    final plans = await repo.listAllPlans();
    expect(plans.any((p) => p['name'] == 'Annual VIP'), isTrue);
    final planUuid = plans.firstWhere((p) => p['name'] == 'Annual VIP')['sync_uuid'].toString();

    final reg = await repo.quickRegisterMember(
      fullName: 'Khaled Omar',
      phone: '01122334455',
      totalPrice: 6000,
      paidNow: 6000,
      durationDays: 365,
      planUuid: planUuid,
      categoryUuid: catUuid,
      invitationLimit: 2,
    );
    final memUuid = reg['membership_uuid'].toString();
    final origEnd = reg['end_date'].toString();

    await repo.createFreeze(
      membershipUuid: memUuid,
      fromDateIso: '2026-12-20',
      toDateIso: '2026-12-26',
      notes: 'Travel',
    );
    final memAfterFreeze = (await db.db.query('memberships', where: 'sync_uuid = ?', whereArgs: [memUuid])).first;
    expect(memAfterFreeze['adjusted_end_date'] != origEnd, isTrue);

    final invCode = await repo.createInvitation(membershipUuid: memUuid, guestName: 'Guest 1');
    expect(invCode, startsWith('INV-'));

    await repo.saveLead(fullName: 'New Prospect', phone: '01555667788', source: 'Instagram');
    final leads = await repo.listLeads(query: 'Prospect');
    expect(leads, hasLength(1));

    await repo.saveExpenseCategory(nameAr: 'صيانة', nameEn: 'Maintenance');
    final expCats = await repo.listExpenseCategories();
    expect(expCats.any((e) => e['name_ar'] == 'صيانة'), isTrue);
  });

  test('Phase 2: membership transfer, branch CRUD, settings save, and dashboard alerts', () async {
    final repo = GymRepository(db: db, vault: vault);

    await repo.saveBranch(name: 'Maadi Branch', code: 'BR-MD', capacity: 200);
    final branches = await repo.listAllBranches();
    expect(branches.any((b) => b['name'] == 'Maadi Branch'), isTrue);

    await repo.saveSettings(brandColor: '#FFD400', floorDisplayStyle: 'bar', workingHours: '6am-12am');
    final settings = await repo.getSettings();
    expect(settings?['floor_display_style'], 'bar');

    final a = await repo.quickRegisterMember(
      fullName: 'Sender Member',
      phone: '01011112222',
      totalPrice: 1200,
      paidNow: 1200,
      durationDays: 5,
    );
    final b = await repo.quickRegisterMember(
      fullName: 'Receiver Member',
      phone: '01033334444',
      totalPrice: 0,
      paidNow: 0,
      durationDays: 1,
      withMembership: false,
    );

    final metrics = await repo.getDashboardMetrics();
    expect((metrics['expiring_soon'] as List).isNotEmpty, isTrue);

    final newCode = await repo.transferMembership(
      sourceMembershipUuid: a['membership_uuid'].toString(),
      targetClientUuid: b['client_uuid'].toString(),
    );
    expect(newCode, isNotEmpty);

    final oldMem = (await db.db.query('memberships', where: 'sync_uuid = ?', whereArgs: [a['membership_uuid']])).first;
    expect(oldMem['status'], 'transferred');
  });

  test('Phase 3: team user, staff attendance, vacation, cash advance, penalty & payroll report', () async {
    final repo = GymRepository(db: db, vault: vault);
    await repo.saveTeamUser(name: 'Coach Omar', roleName: 'coach', salary: 5000);
    final coaches = await repo.listTeamUsers(roleGroup: 'coaches');
    expect(coaches.any((u) => u['name'] == 'Coach Omar'), isTrue);
    final coachUuid = coaches.firstWhere((u) => u['name'] == 'Coach Omar')['sync_uuid'].toString();

    await repo.staffCheckIn(userUuid: coachUuid);
    final att = await repo.listStaffAttendances();
    expect(att.any((a) => a['user_uuid'] == coachUuid), isTrue);
    await repo.staffCheckOut(att.first['sync_uuid'].toString());

    await repo.createVacation(userUuid: coachUuid, fromDateIso: '2026-12-20', toDateIso: '2026-12-21');
    final vacs = await repo.listVacations();
    expect(vacs, isNotEmpty);

    await repo.createCashAdvance(userUuid: coachUuid, amount: 1000, reason: 'Advance');
    await repo.createPenalty(
      userUuid: coachUuid,
      amount: 250,
      dateIso: DateTime.now().toIso8601String().substring(0, 10),
      reason: 'Late',
    );

    final month = DateTime.now().toIso8601String().substring(0, 7);
    final payroll = await repo.getPayrollReport(monthPrefix: month);
    final row = payroll.firstWhere((r) => r['user_uuid'] == coachUuid);
    expect(row['net_salary'], 3750.0);
  });

  test('Phase 4: worktime, workout programs, exercises, nutrition programs & meals', () async {
    final repo = GymRepository(db: db, vault: vault);
    await repo.saveTeamUser(name: 'Coach Sami', roleName: 'coach', salary: 4000);
    final coachUuid = (await repo.listTeamUsers(roleGroup: 'coaches')).first['sync_uuid'].toString();

    await repo.saveWorkTime(
      userUuid: coachUuid,
      dayOfWeek: 'saturday',
      startTime: '09:00',
      endTime: '17:00',
    );
    expect((await repo.listWorkTimes()), isNotEmpty);

    await repo.saveProgram(name: 'Hypertrophy 4-Day', coachUuid: coachUuid);
    expect((await repo.listPrograms()), isNotEmpty);

    await repo.saveExercise(name: 'Bench Press');
    expect((await repo.listExercises()), isNotEmpty);

    await repo.saveNutritionProgram(name: 'Lean Cut 2200kcal');
    expect((await repo.listNutritionPrograms()), isNotEmpty);

    await repo.saveMeal(name: 'Grilled Chicken & Rice', category: 'lunch');
    expect((await repo.listMeals()), isNotEmpty);

    // Verify SyncApplier maps foreign_uuids -> user_uuid/branch_uuid for HR entities
    final applier = SyncApplier(db);
    final applied = await applier.applySnapshotBatch([
      {
        'entity_type': 'worktime',
        'entity_uuid': 'wt-snap-1',
        'payload': {
          'sync_uuid': 'wt-snap-1',
          'sync_version': 1,
          'attributes': {'day_of_week': 'monday', 'start_time': '12:00:00', 'end_time': '00:00:00', 'is_active': 1},
          'foreign_uuids': {'user_id': coachUuid, 'branch_id': null},
        },
      },
      {
        'entity_type': 'attendance',
        'entity_uuid': 'att-snap-1',
        'payload': {
          'sync_uuid': 'att-snap-1',
          'sync_version': 1,
          'attributes': {'check_in': '2026-12-13T09:00:00', 'status': 'present'},
          'foreign_uuids': {'user_id': coachUuid},
        },
      },
      {
        'entity_type': 'vacation',
        'entity_uuid': 'vac-snap-1',
        'payload': {
          'sync_uuid': 'vac-snap-1',
          'sync_version': 1,
          'attributes': {'from_date': '2026-12-20', 'to_date': '2026-12-21', 'type': 'annual', 'status': 'approved'},
          'foreign_uuids': {'user_id': coachUuid},
        },
      },
      {
        'entity_type': 'cash_advance',
        'entity_uuid': 'ca-snap-1',
        'payload': {
          'sync_uuid': 'ca-snap-1',
          'sync_version': 1,
          'attributes': {'amount': 500, 'remaining_amount': 500, 'status': 'approved'},
          'foreign_uuids': {'user_id': coachUuid},
        },
      },
      {
        'entity_type': 'penalty',
        'entity_uuid': 'pen-snap-1',
        'payload': {
          'sync_uuid': 'pen-snap-1',
          'sync_version': 1,
          'attributes': {'amount': 100, 'date': '2026-12-13'},
          'foreign_uuids': {'user_id': coachUuid},
        },
      },
    ]);
    expect(applied, 5);
  });

  test('Staff offline bcrypt authentication and full activity audit log', () async {
    final repo = GymRepository(db: db, vault: vault);
    final admin = await repo.createInitialAdminUser(
      name: 'Manager Mostafa',
      email: 'mostafa@profit.com',
      password: 'Secret123!',
    );
    expect(admin['email'], 'mostafa@profit.com');

    await repo.logoutStaff();
    expect(await repo.restoreLoggedInUser(), isNull);

    await expectLater(
      repo.authenticateStaff(identifier: 'mostafa@profit.com', password: 'wrong'),
      throwsException,
    );

    final authed = await repo.authenticateStaff(
      identifier: 'mostafa@profit.com',
      password: 'Secret123!',
    );
    expect(authed['name'], 'Manager Mostafa');

    final logs = await repo.listActivityLogs();
    expect(logs.any((l) => l['action'] == 'login'), isTrue);
    expect(logs.any((l) => l['action'] == 'login_failed'), isTrue);
    expect(logs.any((l) => l['action'] == 'logout'), isTrue);

    // Branch isolation: admin from Branch 45 MUST NOT be able to login on Branch Khalil
    await db.setState('device_branch_uuid', 'br-khalil');
    await repo.saveTeamUser(
      name: 'Admin 45',
      email: 'a@45.com',
      roleName: 'admin',
      branchUuid: 'br-45',
    );
    await db.db.update(
      'users',
      {'password': authed['password']},
      where: 'email = ?',
      whereArgs: ['a@45.com'],
    );
    await expectLater(
      repo.authenticateStaff(identifier: 'a@45.com', password: 'Secret123!'),
      throwsException,
    );
    await db.setState('device_branch_uuid', '');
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
