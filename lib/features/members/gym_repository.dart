import 'dart:convert';
import 'dart:math';
import 'package:bcrypt/bcrypt.dart';
import 'package:dumbbell_desktop/core/database/local_database.dart';
import 'package:dumbbell_desktop/core/security/secure_vault.dart';
import 'package:uuid/uuid.dart';

/// Offline-First ACID Repository for Members, Memberships, Installments, and Double-Entry Cashbox.
/// Every mutation commits locally in ~2ms and atomically enqueues sync_outbox when in Sync Mode.
class GymRepository {
  GymRepository({required this.db, required this.vault});

  final LocalDatabase db;
  final SecureVault vault;
  final _uuid = const Uuid();

  Future<Map<String, dynamic>> getDashboardMetrics() async {
    final now = DateTime.now();
    final today = now.toIso8601String().substring(0, 10);
    final in7Days = now.add(const Duration(days: 7)).toIso8601String().substring(0, 10);
    final oneHourDt = now.subtract(const Duration(hours: 1));
    final oneHourAgo =
        '${oneHourDt.year}-${oneHourDt.month.toString().padLeft(2, '0')}-${oneHourDt.day.toString().padLeft(2, '0')} '
        '${oneHourDt.hour.toString().padLeft(2, '0')}:${oneHourDt.minute.toString().padLeft(2, '0')}:${oneHourDt.second.toString().padLeft(2, '0')}';

    final branchUuid = (await db.getState('device_branch_uuid'))?.trim() ?? '';
    final hasBranch = branchUuid.isNotEmpty;
    final bWhere = hasBranch ? ' AND branch_uuid = ?' : '';
    final bJoinCi = hasBranch ? ' AND ci.branch_uuid = ?' : '';
    final bJoinM = hasBranch ? ' AND m.branch_uuid = ?' : '';

    final occupancyRows = await db.db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM check_ins WHERE (check_out_time IS NULL OR check_out_time = '') AND replace(check_in_time, 'T', ' ') >= ?$bWhere",
      [oneHourAgo, if (hasBranch) branchUuid],
    );
    final hourlyRows = await db.db.rawQuery('''
      SELECT CAST(substr(check_in_time, 12, 2) AS INTEGER) AS hr, COUNT(*) AS cnt
      FROM check_ins
      WHERE substr(check_in_time, 1, 10) = ?$bWhere
      GROUP BY hr
    ''', [today, if (hasBranch) branchUuid]);
    final hourlyCheckins = <int, int>{
      for (final r in hourlyRows) ((r['hr'] as num?)?.toInt() ?? 0): ((r['cnt'] as num?)?.toInt() ?? 0),
    };
    final checkins = await db.db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM check_ins WHERE substr(check_in_time, 1, 10) = ?$bWhere',
      [today, if (hasBranch) branchUuid],
    );
    final activeMembers = await db.db.rawQuery('''
      SELECT COUNT(*) AS cnt
      FROM memberships m
      LEFT JOIN (
        SELECT DISTINCT membership_uuid
        FROM membership_freezes
        WHERE is_approved = 1 AND from_date <= ? AND to_date >= ?
      ) f ON f.membership_uuid = m.sync_uuid
      WHERE m.status = 'active'
        AND COALESCE(m.adjusted_end_date, m.end_date) >= ?
        AND f.membership_uuid IS NULL$bJoinM
    ''', [today, today, today, if (hasBranch) branchUuid]);
    final expiringCountRow = await db.db.rawQuery('''
      SELECT COUNT(*) AS cnt
      FROM memberships m
      LEFT JOIN (
        SELECT DISTINCT membership_uuid
        FROM membership_freezes
        WHERE is_approved = 1 AND from_date <= ? AND to_date >= ?
      ) f ON f.membership_uuid = m.sync_uuid
      WHERE m.status = 'active'
        AND COALESCE(m.adjusted_end_date, m.end_date) BETWEEN ? AND ?
        AND f.membership_uuid IS NULL$bJoinM
    ''', [today, today, today, in7Days, if (hasBranch) branchUuid]);
    final revenue = await db.db.rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS total FROM transactions WHERE substr(transaction_date, 1, 10) = ? AND amount > 0$bWhere',
      [today, if (hasBranch) branchUuid],
    );
    final expenses = await db.db.rawQuery(
      'SELECT COALESCE(SUM(ABS(amount)), 0) AS total FROM transactions WHERE substr(transaction_date, 1, 10) = ? AND amount < 0$bWhere',
      [today, if (hasBranch) branchUuid],
    );
    final capRow = await db.db.rawQuery(
      hasBranch
          ? 'SELECT COALESCE(SUM(capacity), 140) AS cap FROM branches WHERE is_active = 1 AND sync_uuid = ?'
          : 'SELECT COALESCE(SUM(capacity), 140) AS cap FROM branches WHERE is_active = 1',
      [if (hasBranch) branchUuid],
    );
    final recentCheckIns = await db.db.rawQuery('''
      SELECT ci.check_in_time, ci.check_in_method, c.full_name, c.code, COALESCE(m.adjusted_end_date, m.end_date) AS adjusted_end_date, m.remaining_amount
      FROM check_ins ci
      LEFT JOIN clients c ON c.sync_uuid = ci.client_uuid
      LEFT JOIN memberships m ON m.sync_uuid = ci.membership_uuid
      WHERE substr(ci.check_in_time, 1, 10) = ?$bJoinCi
      ORDER BY ci.check_in_time DESC
      LIMIT 5
    ''', [today, if (hasBranch) branchUuid]);
    final expiringSoon = await db.db.rawQuery('''
      SELECT m.sync_uuid, m.code, COALESCE(m.adjusted_end_date, m.end_date) AS adjusted_end_date, c.full_name, c.phone, c.code AS client_code, p.name AS plan_name
      FROM memberships m
      LEFT JOIN clients c ON c.sync_uuid = m.client_uuid
      LEFT JOIN membership_plans p ON p.sync_uuid = m.membership_plan_uuid
      WHERE m.status = 'active' AND COALESCE(m.adjusted_end_date, m.end_date) BETWEEN ? AND ?$bJoinM
      ORDER BY COALESCE(m.adjusted_end_date, m.end_date) ASC
      LIMIT 15
    ''', [today, in7Days, if (hasBranch) branchUuid]);
    final dueInstallments = await db.db.rawQuery('''
      SELECT m.sync_uuid AS membership_uuid, m.code AS membership_code, m.remaining_amount,
             COALESCE(m.next_installment_date, m.trial_end_date) AS due_date,
             c.full_name, c.code AS client_code, c.phone
      FROM memberships m
      LEFT JOIN clients c ON c.sync_uuid = m.client_uuid
      WHERE m.status = 'active' AND m.is_installment = 1 AND m.remaining_amount > 0$bJoinM
      ORDER BY m.remaining_amount DESC
      LIMIT 15
    ''', [if (hasBranch) branchUuid]);

    final todayCount = (checkins.first['cnt'] as num?)?.toInt() ?? 0;
    final floorOccupancy = (occupancyRows.first['cnt'] as num?)?.toInt() ?? 0;
    final rawCap = (capRow.first['cap'] as num?)?.toInt() ?? 0;
    final capacity = (rawCap > 0 ? rawCap : 140).clamp(1, 100000);
    final settingRow = await getSettings();
    final floorStyle = (settingRow?['floor_display_style'] ?? 'dial').toString();

    final start7d = now.subtract(const Duration(days: 6)).toIso8601String().substring(0, 10);
    final rev7Rows = await db.db.rawQuery('''
      SELECT substr(transaction_date, 1, 10) AS d, COALESCE(SUM(amount), 0) AS total
      FROM transactions
      WHERE substr(transaction_date, 1, 10) >= ? AND amount > 0$bWhere
      GROUP BY substr(transaction_date, 1, 10)
    ''', [start7d, if (hasBranch) branchUuid]);
    final revMap = <String, double>{
      for (final r in rev7Rows) r['d'].toString(): (r['total'] as num?)?.toDouble() ?? 0.0,
    };
    final revenue7d = List.generate(7, (i) {
      final dt = now.subtract(Duration(days: 6 - i));
      final iso = dt.toIso8601String().substring(0, 10);
      return {
        'date': iso,
        'label': '${dt.day}/${dt.month}',
        'total': revMap[iso] ?? 0.0,
      };
    });

    return {
      'today_checkins': todayCount,
      'floor_occupancy': floorOccupancy,
      'hourly_checkins': hourlyCheckins,
      'branch_capacity': capacity,
      'floor_display_style': floorStyle,
      'revenue_7d': revenue7d,
      'active_members': (activeMembers.first['cnt'] as num?)?.toInt() ?? 0,
      'expiring_count': (expiringCountRow.first['cnt'] as num?)?.toInt() ?? expiringSoon.length,
      'today_revenue': (revenue.first['total'] as num?)?.toDouble() ?? 0.0,
      'today_expenses': (expenses.first['total'] as num?)?.toDouble() ?? 0.0,
      'recent_checkins': recentCheckIns,
      'expiring_soon': expiringSoon,
      'due_installments': dueInstallments,
    };
  }

  /// Blazing-fast < 5ms member search using SQLite FTS5 virtual table.
  Future<List<Map<String, Object?>>> searchMembers(String query, {int limit = 30, int offset = 0}) async {
    final q = query.trim();
    if (q.isEmpty) {
      return db.db.rawQuery('''
        SELECT c.*,
          lm.sync_uuid AS latest_membership_uuid,
          lm.code AS latest_membership_code,
          lm.status AS latest_status,
          lm.adjusted_end_date AS latest_end_date,
          lm.remaining_amount AS latest_remaining,
          lp.name AS latest_plan_name
        FROM clients c
        LEFT JOIN memberships lm ON lm.id = (
          SELECT m.id FROM memberships m WHERE m.client_uuid = c.sync_uuid ORDER BY m.adjusted_end_date DESC LIMIT 1
        )
        LEFT JOIN membership_plans lp ON lp.sync_uuid = lm.membership_plan_uuid
        ORDER BY c.id DESC
        LIMIT ? OFFSET ?
      ''', [limit, offset]);
    }

    final sanitized = q.replaceAll('"', '').replaceAll("'", '');
    try {
      return await db.db.rawQuery('''
        SELECT c.*,
          lm.sync_uuid AS latest_membership_uuid,
          lm.code AS latest_membership_code,
          lm.status AS latest_status,
          lm.adjusted_end_date AS latest_end_date,
          lm.remaining_amount AS latest_remaining,
          lp.name AS latest_plan_name
        FROM clients c
        JOIN clients_fts f ON f.rowid = c.id
        LEFT JOIN memberships lm ON lm.id = (
          SELECT m.id FROM memberships m WHERE m.client_uuid = c.sync_uuid ORDER BY m.adjusted_end_date DESC LIMIT 1
        )
        LEFT JOIN membership_plans lp ON lp.sync_uuid = lm.membership_plan_uuid
        WHERE clients_fts MATCH ?
        LIMIT ? OFFSET ?
      ''', ['$sanitized*', limit, offset]);
    } catch (_) {
      return db.db.query(
        'clients',
        where: 'full_name LIKE ? OR code LIKE ? OR phone LIKE ?',
        whereArgs: ['%$q%', '%$q%', '%$q%'],
        limit: limit,
        offset: offset,
      );
    }
  }

  Future<List<Map<String, Object?>>> listBranches() =>
      db.db.query('branches', where: 'is_active = 1', orderBy: 'name ASC');

  Future<List<Map<String, Object?>>> listPlans() => db.db.rawQuery('''
        SELECT p.*, mc.name AS category_name
        FROM membership_plans p
        LEFT JOIN membership_categories mc ON mc.sync_uuid = p.membership_category_uuid
        WHERE p.is_active = 1
        ORDER BY p.name ASC
      ''');

  static const Map<String, Set<String>> _roleGroups = {
    'coaches': {'coach', 'senior_coach', 'head_coach', 'trainer', 'pt'},
    'sales': {'sale', 'sale_manager', 'sales', 'reception', 'receptionist'},
    'managers': {'admin', 'manager', 'supervisor', 'owner'},
    'workers': {'worker', 'cleaner', 'maintenance', 'security'},
  };

  Set<String> _parseRoleNames(Object? raw) {
    final str = (raw ?? '').toString().trim();
    if (str.isEmpty) return {};
    try {
      final decoded = jsonDecode(str);
      if (decoded is List) {
        return decoded.map((e) => e.toString().trim().toLowerCase()).where((e) => e.isNotEmpty).toSet();
      }
    } catch (_) {}
    return str
        .replaceAll('[', '')
        .replaceAll(']', '')
        .replaceAll('"', '')
        .replaceAll("'", '')
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();
  }

  Future<String?> _activeBranchScopeUuid() async {
    final deviceBranch = await _effectiveDeviceBranchUuid();
    if (deviceBranch != null && deviceBranch.isNotEmpty) return deviceBranch;
    final userUuid = await db.getState('logged_in_user_uuid');
    if (userUuid != null && userUuid.isNotEmpty) {
      final rows = await db.db.query(
        'users',
        columns: ['branch_uuid'],
        where: 'sync_uuid = ?',
        whereArgs: [userUuid],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final b = (rows.first['branch_uuid'] ?? '').toString().trim();
        if (b.isNotEmpty) return b;
      }
    }
    return null;
  }

  Future<List<Map<String, Object?>>> listTrainers() async {
    final activeBranch = await _activeBranchScopeUuid();
    final rows = activeBranch != null
        ? await db.db.query('users', where: 'is_active = 1 AND branch_uuid = ?', whereArgs: [activeBranch], orderBy: 'name ASC')
        : await db.db.query('users', where: 'is_active = 1', orderBy: 'name ASC');
    return rows.where((u) {
      final roles = _parseRoleNames(u['role_names']);
      return roles.any((r) => _roleGroups['coaches']!.contains(r));
    }).toList();
  }

  Future<List<Map<String, Object?>>> listTransactions({
    int limit = 30,
    int offset = 0,
    String query = '',
    String type = 'all',
    int? paymentMethod,
  }) {
    final where = <String>[];
    final args = <Object?>[];
    if (type != 'all' && type.isNotEmpty) {
      where.add('t.type = ?');
      args.add(type);
    }
    if (paymentMethod != null) {
      where.add('t.payment_method = ?');
      args.add(paymentMethod);
    }
    final q = query.trim();
    if (q.isNotEmpty) {
      where.add('(c.full_name LIKE ? OR t.notes LIKE ?)');
      args.addAll(['%$q%', '%$q%']);
    }
    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    args.addAll([limit, offset]);
    return db.db.rawQuery('''
      SELECT t.*, c.full_name AS client_name
      FROM transactions t
      LEFT JOIN clients c ON c.sync_uuid = t.client_uuid
      $whereSql
      ORDER BY t.transaction_date DESC, t.created_at DESC, t.id DESC
      LIMIT ? OFFSET ?
    ''', args);
  }


  /// Quick Onboarding: Client + optional Membership + Transaction + Installment
  /// saved in ONE all-or-nothing SQLite transaction (with sync_outbox rows).
  Future<Map<String, dynamic>> quickRegisterMember({
    required String fullName,
    required String phone,
    required double totalPrice,
    required double paidNow,
    required int durationDays,
    String? whatsapp,
    String? gender,
    String? branchUuid,
    String? planUuid,
    String? categoryUuid,
    String? trainerUuid,
    String membershipType = 'mix',
    String? startDateIso,
    bool? forceInstallment,
    String? dueDateIso,
    int paymentMethod = 1,
    int? totalSessions,
    int invitationLimit = 0,
    String? notes,
    bool withMembership = true,
    bool checkInImmediately = false,
  }) async {
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';

    var effectiveBranchUuid = branchUuid;
    if (effectiveBranchUuid == null || effectiveBranchUuid.isEmpty) {
      final branches = await db.db.query('branches', limit: 1);
      effectiveBranchUuid = branches.isNotEmpty ? branches.first['sync_uuid']?.toString() : null;
    }

    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final parsedStart = (startDateIso != null && startDateIso.isNotEmpty)
        ? DateTime.tryParse(startDateIso) ?? now
        : now;
    final startDate = parsedStart.toIso8601String().substring(0, 10);
    final endDate = parsedStart.add(Duration(days: durationDays)).toIso8601String().substring(0, 10);
    final remaining = (totalPrice - paidNow).clamp(0.0, double.infinity);
    final isInstallment = forceInstallment ?? (remaining > 0.01);
    final trialEnd = isInstallment
        ? ((dueDateIso != null && dueDateIso.isNotEmpty)
            ? dueDateIso
            : parsedStart.add(const Duration(days: 30)).toIso8601String().substring(0, 10))
        : null;

    final clientUuid = _uuid.v4();
    final clientCode = 'CL-${_randomCode(8)}';
    final membershipUuid = _uuid.v4();
    final membershipCode = _randomCode(8);
    final txUuid = _uuid.v4();
    final installmentUuid = _uuid.v4();
    final checkInUuid = _uuid.v4();

    await db.atomic<void>((txn) async {
      await txn.insert('clients', {
        'sync_uuid': clientUuid,
        'sync_version': 1,
        'branch_uuid': effectiveBranchUuid,
        'code': clientCode,
        'full_name': fullName.trim(),
        'phone': phone.trim(),
        'whatsapp': whatsapp?.trim().isNotEmpty == true ? whatsapp!.trim() : null,
        'gender': gender?.trim().isNotEmpty == true ? gender!.trim() : null,
        'notes': !withMembership && notes?.trim().isNotEmpty == true ? notes!.trim() : null,
        'is_active': 1,
        'created_at': nowIso,
        'updated_at': nowIso,
      });

      if (withMembership) {
        await txn.insert('memberships', {
          'sync_uuid': membershipUuid,
          'sync_version': 1,
          'branch_uuid': effectiveBranchUuid,
          'client_uuid': clientUuid,
          'trainer_uuid': trainerUuid?.isNotEmpty == true ? trainerUuid : null,
          'membership_category_uuid': categoryUuid,
          'membership_plan_uuid': planUuid,
          'code': membershipCode,
          'start_date': startDate,
          'end_date': endDate,
          'adjusted_end_date': endDate,
          'total_price': totalPrice,
          'price_paid': paidNow,
          'remaining_amount': remaining,
          'is_installment': isInstallment ? 1 : 0,
          'trial_end_date': trialEnd,
          'next_installment_date': trialEnd,
          'status': 'active',
          'total_sessions': totalSessions,
          'sessions_used': checkInImmediately ? 1 : 0,
          'invitation_limit': invitationLimit,
          'membership_type': membershipType,
          'payment_method': paymentMethod,
          'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
          'created_at': nowIso,
          'updated_at': nowIso,
        });
        if (paidNow > 0) {
          await txn.insert('transactions', {
            'sync_uuid': txUuid,
            'sync_version': 1,
            'branch_uuid': effectiveBranchUuid,
            'client_uuid': clientUuid,
            'membership_uuid': membershipUuid,
            'amount': paidNow,
            'type': 'upfront',
            'payment_method': paymentMethod,
            'transaction_date': nowIso,
            'notes': 'اشتراك جديد: ${fullName.trim()}',
            'created_at': nowIso,
            'updated_at': nowIso,
          });
        }
        if (isInstallment && remaining > 0.01) {
          await txn.insert('membership_installments', {
            'sync_uuid': installmentUuid,
            'sync_version': 1,
            'branch_uuid': effectiveBranchUuid,
            'membership_uuid': membershipUuid,
            'installment_number': 1,
            'amount': remaining,
            'due_date': trialEnd!,
            'status': 'pending',
            'created_at': nowIso,
            'updated_at': nowIso,
          });
        }
        if (checkInImmediately) {
          await txn.insert('check_ins', {
            'sync_uuid': checkInUuid,
            'sync_version': 1,
            'branch_uuid': effectiveBranchUuid,
            'client_uuid': clientUuid,
            'membership_uuid': membershipUuid,
            'check_in_time': nowIso,
            'check_in_method': 'manual',
            'created_at': nowIso,
            'updated_at': nowIso,
          });
        }
      }

      if (!syncEnabled) return;

      await db.enqueueInTxn(txn,
          entityType: 'client',
          entityUuid: clientUuid,
          priority: 45,
          originNode: origin,
          branchUuid: effectiveBranchUuid,
          payload: {
            'sync_uuid': clientUuid,
            'sync_version': 1,
            'attributes': {
              'code': clientCode,
              'full_name': fullName.trim(),
              'phone': phone.trim(),
              if (whatsapp?.trim().isNotEmpty == true) 'whatsapp': whatsapp!.trim(),
              if (gender?.trim().isNotEmpty == true) 'gender': gender!.trim(),
              if (!withMembership && notes?.trim().isNotEmpty == true) 'notes': notes!.trim(),
              'is_active': true,
            },
            'foreign_uuids': {'branch_id': effectiveBranchUuid},
            'created_at': nowIso,
            'updated_at': nowIso,
          });

      if (!withMembership) return;

      await db.enqueueInTxn(txn,
          entityType: 'membership',
          entityUuid: membershipUuid,
          priority: 50,
          originNode: origin,
          branchUuid: effectiveBranchUuid,
          payload: {
            'sync_uuid': membershipUuid,
            'sync_version': 1,
            'attributes': {
              'code': membershipCode,
              'start_date': startDate,
              'end_date': endDate,
              'adjusted_end_date': endDate,
              'total_price': totalPrice,
              'price_paid': paidNow,
              'remaining_amount': remaining,
              'is_installment': isInstallment,
              'trial_end_date': trialEnd,
              'next_installment_date': trialEnd,
              'status': 'active',
              if (totalSessions != null) 'total_sessions': totalSessions,
              'sessions_used': checkInImmediately ? 1 : 0,
              'invitation_limit': invitationLimit,
              'membership_type': membershipType,
              'payment_method': paymentMethod,
              if (notes?.trim().isNotEmpty == true) 'notes': notes!.trim(),
            },
            'foreign_uuids': {
              'branch_id': effectiveBranchUuid,
              'client_id': clientUuid,
              if (trainerUuid?.isNotEmpty == true) 'trainer_id': trainerUuid,
              'membership_category_id': categoryUuid,
              'membership_plan_id': planUuid,
            },
            'created_at': nowIso,
            'updated_at': nowIso,
          });
      if (isInstallment && remaining > 0.01) {
        await db.enqueueInTxn(txn,
            entityType: 'membership_installment',
            entityUuid: installmentUuid,
            priority: 55,
            originNode: origin,
            branchUuid: effectiveBranchUuid,
            payload: {
              'sync_uuid': installmentUuid,
              'sync_version': 1,
              'attributes': {
                'installment_number': 1,
                'amount': remaining,
                'due_date': trialEnd,
                'status': 'pending',
              },
              'foreign_uuids': {
                'branch_id': effectiveBranchUuid,
                'membership_id': membershipUuid,
              },
              'created_at': nowIso,
              'updated_at': nowIso,
            });
      }
      if (paidNow > 0) {
        await db.enqueueInTxn(txn,
            entityType: 'transaction',
            entityUuid: txUuid,
            priority: 80,
            originNode: origin,
            branchUuid: effectiveBranchUuid,
            payload: {
              'sync_uuid': txUuid,
              'sync_version': 1,
              'attributes': {
                'amount': paidNow,
                'type': 'upfront',
                'payment_method': paymentMethod,
                'transaction_date': nowIso,
                'notes': 'اشتراك جديد: ${fullName.trim()}',
              },
              'foreign_uuids': {
                'branch_id': effectiveBranchUuid,
                'client_id': clientUuid,
                'membership_id': membershipUuid,
              },
              'created_at': nowIso,
              'updated_at': nowIso,
            });
      }
      if (checkInImmediately) {
        await db.enqueueInTxn(txn,
            entityType: 'check_in',
            entityUuid: checkInUuid,
            priority: 90,
            originNode: origin,
            branchUuid: effectiveBranchUuid,
            payload: {
              'sync_uuid': checkInUuid,
              'sync_version': 1,
              'attributes': {
                'check_in_time': nowIso,
                'check_in_method': 'manual',
              },
              'foreign_uuids': {
                'branch_id': effectiveBranchUuid,
                'client_id': clientUuid,
                'membership_id': membershipUuid,
              },
              'created_at': nowIso,
              'updated_at': nowIso,
            });
      }
    }, notifyTables: {'clients', 'memberships', 'transactions', 'membership_installments', 'check_ins'});

    await logActivity(
      action: 'create_member',
      entityType: 'client',
      entityUuid: clientUuid,
      description: withMembership
          ? 'تسجيل عضو جديد: ${fullName.trim()} ($clientCode) + اشتراك $membershipCode (مدفوع ${paidNow.toStringAsFixed(0)} ج.م)'
          : 'تسجيل عضو جديد: ${fullName.trim()} ($clientCode)',
    );

    return {
      'client_uuid': clientUuid,
      'client_code': clientCode,
      'membership_uuid': withMembership ? membershipUuid : null,
      'membership_code': withMembership ? membershipCode : null,
      'end_date': endDate,
      'remaining': remaining,
    };
  }

  /// Create a new membership for an existing member (matching Web MembershipFormModal).
  Future<Map<String, dynamic>> createMembershipForClient({
    required String clientUuid,
    required String clientName,
    required double totalPrice,
    required double paidNow,
    required int durationDays,
    String? branchUuid,
    String? planUuid,
    String? categoryUuid,
    String? trainerUuid,
    String membershipType = 'mix',
    String? startDateIso,
    bool isInstallment = false,
    String? dueDateIso,
    int paymentMethod = 1,
    int? totalSessions,
    int invitationLimit = 0,
    String? notes,
    bool checkInImmediately = false,
  }) async {
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';

    var effectiveBranchUuid = branchUuid;
    if (effectiveBranchUuid == null || effectiveBranchUuid.isEmpty) {
      final branches = await db.db.query('branches', limit: 1);
      effectiveBranchUuid = branches.isNotEmpty ? branches.first['sync_uuid']?.toString() : null;
    }

    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final parsedStart = (startDateIso != null && startDateIso.isNotEmpty)
        ? DateTime.tryParse(startDateIso) ?? now
        : now;
    final startDate = parsedStart.toIso8601String().substring(0, 10);
    final endDate = parsedStart.add(Duration(days: durationDays)).toIso8601String().substring(0, 10);
    final remaining = (totalPrice - paidNow).clamp(0.0, double.infinity);
    final installmentActive = isInstallment && remaining > 0.01;
    final trialEnd = installmentActive
        ? ((dueDateIso != null && dueDateIso.isNotEmpty)
            ? dueDateIso
            : parsedStart.add(const Duration(days: 30)).toIso8601String().substring(0, 10))
        : null;

    final membershipUuid = _uuid.v4();
    final membershipCode = _randomCode(8);
    final txUuid = _uuid.v4();
    final installmentUuid = _uuid.v4();
    final checkInUuid = _uuid.v4();

    await db.atomic<void>((txn) async {
      await txn.insert('memberships', {
        'sync_uuid': membershipUuid,
        'sync_version': 1,
        'branch_uuid': effectiveBranchUuid,
        'client_uuid': clientUuid,
        'trainer_uuid': trainerUuid?.isNotEmpty == true ? trainerUuid : null,
        'membership_category_uuid': categoryUuid,
        'membership_plan_uuid': planUuid,
        'code': membershipCode,
        'start_date': startDate,
        'end_date': endDate,
        'adjusted_end_date': endDate,
        'total_price': totalPrice,
        'price_paid': paidNow,
        'remaining_amount': remaining,
        'is_installment': installmentActive ? 1 : 0,
        'trial_end_date': trialEnd,
        'next_installment_date': trialEnd,
        'status': 'active',
        'total_sessions': totalSessions,
        'sessions_used': checkInImmediately ? 1 : 0,
        'invitation_limit': invitationLimit,
        'membership_type': membershipType,
        'payment_method': paymentMethod,
        'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
        'created_at': nowIso,
        'updated_at': nowIso,
      });

      if (paidNow > 0) {
        await txn.insert('transactions', {
          'sync_uuid': txUuid,
          'sync_version': 1,
          'branch_uuid': effectiveBranchUuid,
          'client_uuid': clientUuid,
          'membership_uuid': membershipUuid,
          'amount': paidNow,
          'type': 'upfront',
          'payment_method': paymentMethod,
          'transaction_date': nowIso,
          'notes': 'تجديد/اشتراك: $clientName',
          'created_at': nowIso,
          'updated_at': nowIso,
        });
      }

      if (installmentActive) {
        await txn.insert('membership_installments', {
          'sync_uuid': installmentUuid,
          'sync_version': 1,
          'branch_uuid': effectiveBranchUuid,
          'membership_uuid': membershipUuid,
          'installment_number': 1,
          'amount': remaining,
          'due_date': trialEnd!,
          'status': 'pending',
          'created_at': nowIso,
          'updated_at': nowIso,
        });
      }

      if (checkInImmediately) {
        await txn.insert('check_ins', {
          'sync_uuid': checkInUuid,
          'sync_version': 1,
          'branch_uuid': effectiveBranchUuid,
          'client_uuid': clientUuid,
          'membership_uuid': membershipUuid,
          'check_in_time': nowIso,
          'check_in_method': 'manual',
          'created_at': nowIso,
          'updated_at': nowIso,
        });
      }

      if (!syncEnabled) return;

      await db.enqueueInTxn(txn,
          entityType: 'membership',
          entityUuid: membershipUuid,
          priority: 50,
          originNode: origin,
          branchUuid: effectiveBranchUuid,
          payload: {
            'sync_uuid': membershipUuid,
            'sync_version': 1,
            'attributes': {
              'code': membershipCode,
              'start_date': startDate,
              'end_date': endDate,
              'adjusted_end_date': endDate,
              'total_price': totalPrice,
              'price_paid': paidNow,
              'remaining_amount': remaining,
              'is_installment': installmentActive,
              'trial_end_date': trialEnd,
              'next_installment_date': trialEnd,
              'status': 'active',
              if (totalSessions != null) 'total_sessions': totalSessions,
              'sessions_used': checkInImmediately ? 1 : 0,
              'invitation_limit': invitationLimit,
              'membership_type': membershipType,
              'payment_method': paymentMethod,
              if (notes?.trim().isNotEmpty == true) 'notes': notes!.trim(),
            },
            'foreign_uuids': {
              'branch_id': effectiveBranchUuid,
              'client_id': clientUuid,
              if (trainerUuid?.isNotEmpty == true) 'trainer_id': trainerUuid,
              'membership_category_id': categoryUuid,
              'membership_plan_id': planUuid,
            },
            'created_at': nowIso,
            'updated_at': nowIso,
          });

      if (installmentActive) {
        await db.enqueueInTxn(txn,
            entityType: 'membership_installment',
            entityUuid: installmentUuid,
            priority: 55,
            originNode: origin,
            branchUuid: effectiveBranchUuid,
            payload: {
              'sync_uuid': installmentUuid,
              'sync_version': 1,
              'attributes': {
                'installment_number': 1,
                'amount': remaining,
                'due_date': trialEnd,
                'status': 'pending',
              },
              'foreign_uuids': {
                'branch_id': effectiveBranchUuid,
                'membership_id': membershipUuid,
              },
              'created_at': nowIso,
              'updated_at': nowIso,
            });
      }

      if (paidNow > 0) {
        await db.enqueueInTxn(txn,
            entityType: 'transaction',
            entityUuid: txUuid,
            priority: 80,
            originNode: origin,
            branchUuid: effectiveBranchUuid,
            payload: {
              'sync_uuid': txUuid,
              'sync_version': 1,
              'attributes': {
                'amount': paidNow,
                'type': 'upfront',
                'payment_method': paymentMethod,
                'transaction_date': nowIso,
                'notes': 'تجديد/اشتراك: $clientName',
              },
              'foreign_uuids': {
                'branch_id': effectiveBranchUuid,
                'client_id': clientUuid,
                'membership_id': membershipUuid,
              },
              'created_at': nowIso,
              'updated_at': nowIso,
            });
      }

      if (checkInImmediately) {
        await db.enqueueInTxn(txn,
            entityType: 'check_in',
            entityUuid: checkInUuid,
            priority: 90,
            originNode: origin,
            branchUuid: effectiveBranchUuid,
            payload: {
              'sync_uuid': checkInUuid,
              'sync_version': 1,
              'attributes': {
                'check_in_time': nowIso,
                'check_in_method': 'manual',
              },
              'foreign_uuids': {
                'branch_id': effectiveBranchUuid,
                'client_id': clientUuid,
                'membership_id': membershipUuid,
              },
              'created_at': nowIso,
              'updated_at': nowIso,
            });
      }
    }, notifyTables: {'memberships', 'transactions', 'membership_installments', 'check_ins'});

    await logActivity(
      action: 'create_membership',
      entityType: 'membership',
      entityUuid: membershipUuid,
      description: 'تفعيل اشتراك ($membershipCode) للعضو $clientName (مدفوع ${paidNow.toStringAsFixed(0)} ج.م)',
    );

    return {
      'membership_uuid': membershipUuid,
      'membership_code': membershipCode,
      'end_date': endDate,
      'remaining': remaining,
    };
  }

  /// Collect remaining/installment balance on an existing membership atomically.
  Future<Map<String, dynamic>> collectBalance({
    required String membershipUuid,
    required double amount,
    int paymentMethod = 1,
  }) async {
    final memRows = await db.db.query(
      'memberships',
      where: 'sync_uuid = ?',
      whereArgs: [membershipUuid],
      limit: 1,
    );
    if (memRows.isEmpty) {
      throw Exception('لم يتم العثور على الاشتراك.');
    }
    final mem = memRows.first;
    final currentPaid = (mem['price_paid'] as num?)?.toDouble() ?? 0.0;
    final totalPrice = (mem['total_price'] as num?)?.toDouble() ?? 0.0;
    final currentRemaining = (mem['remaining_amount'] as num?)?.toDouble() ?? 0.0;
    final collectAmt = amount.clamp(0.0, currentRemaining);
    if (collectAmt <= 0) {
      throw Exception('المبلغ المطلوب تحصيله غير صالح.');
    }

    final newPaid = currentPaid + collectAmt;
    final newRemaining = (totalPrice - newPaid).clamp(0.0, double.infinity);
    final stillInstallment = newRemaining > 0.01;
    final clientUuid = mem['client_uuid']?.toString() ?? '';
    final branchUuid = mem['branch_uuid']?.toString();
    final newVersion = ((mem['sync_version'] as num?)?.toInt() ?? 1) + 1;

    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final nowIso = DateTime.now().toIso8601String();
    final txUuid = _uuid.v4();

    await db.atomic<void>((txn) async {
      await txn.update(
        'memberships',
        {
          'price_paid': newPaid,
          'remaining_amount': newRemaining,
          'is_installment': stillInstallment ? 1 : 0,
          'sync_version': newVersion,
          'updated_at': nowIso,
        },
        where: 'sync_uuid = ?',
        whereArgs: [membershipUuid],
      );

      final pendingInst = await txn.query(
        'membership_installments',
        where: "membership_uuid = ? AND status = 'pending'",
        whereArgs: [membershipUuid],
        orderBy: 'installment_number ASC',
      );
      if (!stillInstallment && pendingInst.isNotEmpty) {
        for (final inst in pendingInst) {
          await txn.update(
            'membership_installments',
            {
              'status': 'paid',
              'paid_at': nowIso,
              'sync_version': ((inst['sync_version'] as num?)?.toInt() ?? 1) + 1,
              'updated_at': nowIso,
            },
            where: 'sync_uuid = ?',
            whereArgs: [inst['sync_uuid']],
          );
        }
      }

      await txn.insert('transactions', {
        'sync_uuid': txUuid,
        'sync_version': 1,
        'branch_uuid': branchUuid,
        'client_uuid': clientUuid,
        'membership_uuid': membershipUuid,
        'amount': collectAmt,
        'type': 'installment',
        'payment_method': paymentMethod,
        'transaction_date': nowIso,
        'notes': 'تحصيل متبقي اشتراك (${mem['code']})',
        'created_at': nowIso,
        'updated_at': nowIso,
      });

      if (!syncEnabled) return;

      await db.enqueueInTxn(txn,
          entityType: 'membership',
          entityUuid: membershipUuid,
          priority: 50,
          originNode: origin,
          branchUuid: branchUuid,
          changedFields: ['price_paid', 'remaining_amount', 'is_installment'],
          payload: {
            'sync_uuid': membershipUuid,
            'sync_version': newVersion,
            'attributes': {
              'price_paid': newPaid,
              'remaining_amount': newRemaining,
              'is_installment': stillInstallment,
            },
            'foreign_uuids': {
              'branch_id': branchUuid,
              'client_id': clientUuid,
            },
            'created_at': mem['created_at'] ?? nowIso,
            'updated_at': nowIso,
          });

      if (!stillInstallment && pendingInst.isNotEmpty) {
        for (final inst in pendingInst) {
          await db.enqueueInTxn(txn,
              entityType: 'membership_installment',
              entityUuid: inst['sync_uuid'].toString(),
              priority: 55,
              originNode: origin,
              branchUuid: branchUuid,
              changedFields: ['status', 'paid_at'],
              payload: {
                'sync_uuid': inst['sync_uuid'].toString(),
                'sync_version': ((inst['sync_version'] as num?)?.toInt() ?? 1) + 1,
                'attributes': {
                  'status': 'paid',
                  'paid_at': nowIso,
                },
                'foreign_uuids': {
                  'branch_id': branchUuid,
                  'membership_id': membershipUuid,
                },
                'created_at': inst['created_at'] ?? nowIso,
                'updated_at': nowIso,
              });
        }
      }

      await db.enqueueInTxn(txn,
          entityType: 'transaction',
          entityUuid: txUuid,
          priority: 80,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': txUuid,
            'sync_version': 1,
            'attributes': {
              'amount': collectAmt,
              'type': 'installment',
              'payment_method': paymentMethod,
              'transaction_date': nowIso,
              'notes': 'تحصيل متبقي اشتراك (${mem['code']})',
            },
            'foreign_uuids': {
              'branch_id': effectiveBranchUuidOrNull(branchUuid),
              'client_id': clientUuid,
              'membership_id': membershipUuid,
            },
            'created_at': nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'memberships', 'transactions', 'membership_installments'});

    await logActivity(
      action: 'collect_balance',
      entityType: 'membership',
      entityUuid: membershipUuid,
      description: 'تحصيل مبلغ ${collectAmt.toStringAsFixed(0)} ج.م لاشتراك (${mem['code']})',
    );

    return {
      'membership_code': mem['code'],
      'collected': collectAmt,
      'remaining': newRemaining,
      'end_date': mem['adjusted_end_date'],
    };
  }

  String? effectiveBranchUuidOrNull(String? v) => (v != null && v.isNotEmpty) ? v : null;

  /// Expense + its negative ledger Transaction saved together atomically.
  Future<void> recordExpense({
    required double amount,
    required String notes,
    int paymentMethod = 1,
    String? expenseCategoryUuid,
  }) async {
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branches = await db.db.query('branches', limit: 1);
    final branchUuid = branches.isNotEmpty ? branches.first['sync_uuid']?.toString() : null;

    final nowIso = DateTime.now().toIso8601String();
    final expUuid = _uuid.v4();
    final txUuid = _uuid.v4();
    final abs = amount.abs();

    await db.atomic<void>((txn) async {
      await txn.insert('expenses', {
        'sync_uuid': expUuid,
        'sync_version': 1,
        'branch_uuid': branchUuid,
        'expense_category_uuid': expenseCategoryUuid,
        'amount': abs,
        'payment_method': paymentMethod,
        'notes': notes.trim(),
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      await txn.insert('transactions', {
        'sync_uuid': txUuid,
        'sync_version': 1,
        'branch_uuid': branchUuid,
        'transactionable_entity': 'expense',
        'transactionable_uuid': expUuid,
        'amount': -abs,
        'type': 'expense',
        'payment_method': paymentMethod,
        'transaction_date': nowIso,
        'notes': 'مصروف: ${notes.trim()}',
        'created_at': nowIso,
        'updated_at': nowIso,
      });

      if (!syncEnabled) return;

      await db.enqueueInTxn(txn,
          entityType: 'expense',
          entityUuid: expUuid,
          priority: 75,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': expUuid,
            'sync_version': 1,
            'attributes': {
              'amount': abs,
              'payment_method': paymentMethod,
              'notes': notes.trim(),
            },
            'foreign_uuids': {
              'branch_id': branchUuid,
              if (expenseCategoryUuid != null && expenseCategoryUuid.isNotEmpty)
                'expense_category_id': expenseCategoryUuid,
            },
            'created_at': nowIso,
            'updated_at': nowIso,
          });
      await db.enqueueInTxn(txn,
          entityType: 'transaction',
          entityUuid: txUuid,
          priority: 80,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': txUuid,
            'sync_version': 1,
            'attributes': {
              'amount': -abs,
              'type': 'expense',
              'payment_method': paymentMethod,
              'transaction_date': nowIso,
              'notes': 'مصروف: ${notes.trim()}',
            },
            'foreign_uuids': {'branch_id': branchUuid},
            'morph_uuid': {'entity': 'expense', 'uuid': expUuid},
            'created_at': nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'expenses', 'transactions'});

    await logActivity(
      action: 'record_expense',
      entityType: 'expense',
      entityUuid: expUuid,
      description: 'تسجيل مصروف ${abs.toStringAsFixed(0)} ج.م: ${notes.trim()}',
    );
  }

  // ---------------------------------------------------------------------------
  // Phase 1 Web-Parity Operations (Memberships, Plans, Categories, Freezes,
  // Invitations, Leads, Check-ins, Expense Categories, Client Profile)
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> getClientProfile(String clientUuid) async {
    final clientRows = await db.db.query('clients', where: 'sync_uuid = ?', whereArgs: [clientUuid], limit: 1);
    if (clientRows.isEmpty) throw Exception('العضو غير موجود.');
    final memberships = await db.db.rawQuery('''
      SELECT m.*, p.name AS plan_name, u.name AS trainer_name
      FROM memberships m
      LEFT JOIN membership_plans p ON p.sync_uuid = m.membership_plan_uuid
      LEFT JOIN users u ON u.sync_uuid = m.trainer_uuid
      WHERE m.client_uuid = ?
      ORDER BY m.created_at DESC
    ''', [clientUuid]);
    final checkIns = await db.db.rawQuery('''
      SELECT ci.*, m.code AS membership_code
      FROM check_ins ci
      LEFT JOIN memberships m ON m.sync_uuid = ci.membership_uuid
      WHERE ci.client_uuid = ?
      ORDER BY ci.check_in_time DESC
      LIMIT 40
    ''', [clientUuid]);
    final txs = await db.db.rawQuery('''
      SELECT t.* FROM transactions t
      WHERE t.client_uuid = ?
      ORDER BY t.transaction_date DESC, t.created_at DESC, t.id DESC
      LIMIT 40
    ''', [clientUuid]);
    return {
      'client': clientRows.first,
      'memberships': memberships,
      'check_ins': checkIns,
      'transactions': txs,
    };
  }

  Future<void> updateClient({
    required String clientUuid,
    required String fullName,
    required String phone,
    String? whatsapp,
    String? gender,
    String? address,
    String? notes,
    bool isActive = true,
  }) async {
    final existing = await db.db.query('clients', where: 'sync_uuid = ?', whereArgs: [clientUuid], limit: 1);
    if (existing.isEmpty) throw Exception('العضو غير موجود.');
    final row = existing.first;
    final newVersion = ((row['sync_version'] as num?)?.toInt() ?? 1) + 1;
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branchUuid = row['branch_uuid']?.toString();

    await db.atomic<void>((txn) async {
      await txn.update(
        'clients',
        {
          'full_name': fullName.trim(),
          'phone': phone.trim(),
          'whatsapp': whatsapp?.trim().isNotEmpty == true ? whatsapp!.trim() : null,
          'gender': gender?.trim().isNotEmpty == true ? gender!.trim() : null,
          'address': address?.trim().isNotEmpty == true ? address!.trim() : null,
          'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
          'is_active': isActive ? 1 : 0,
          'sync_version': newVersion,
          'updated_at': nowIso,
        },
        where: 'sync_uuid = ?',
        whereArgs: [clientUuid],
      );
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'client',
          entityUuid: clientUuid,
          priority: 45,
          originNode: origin,
          branchUuid: branchUuid,
          changedFields: ['full_name', 'phone', 'whatsapp', 'gender', 'address', 'notes', 'is_active'],
          payload: {
            'sync_uuid': clientUuid,
            'sync_version': newVersion,
            'attributes': {
              'full_name': fullName.trim(),
              'phone': phone.trim(),
              'whatsapp': whatsapp?.trim().isNotEmpty == true ? whatsapp!.trim() : null,
              'gender': gender?.trim().isNotEmpty == true ? gender!.trim() : null,
              'address': address?.trim().isNotEmpty == true ? address!.trim() : null,
              'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
              'is_active': isActive,
            },
            'foreign_uuids': {'branch_id': branchUuid},
            'created_at': row['created_at'] ?? nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'clients'});
  }

  Future<List<Map<String, Object?>>> listMemberships({
    String? status,
    String query = '',
    int limit = 30,
    int offset = 0,
  }) async {
    final whereParts = <String>[];
    final args = <Object?>[];
    if (status != null && status.isNotEmpty && status != 'all') {
      whereParts.add('m.status = ?');
      args.add(status);
    }
    final q = query.trim();
    if (q.isNotEmpty) {
      whereParts.add('(c.full_name LIKE ? OR c.phone LIKE ? OR c.code LIKE ? OR m.code LIKE ?)');
      args.addAll(['%$q%', '%$q%', '%$q%', '%$q%']);
    }
    final whereSql = whereParts.isEmpty ? '' : 'WHERE ${whereParts.join(' AND ')}';
    args.addAll([limit, offset]);
    return db.db.rawQuery('''
      SELECT m.*, c.full_name AS client_name, c.phone AS client_phone, c.code AS client_code,
             p.name AS plan_name, p.can_freeze AS plan_can_freeze, p.max_freeze_days, p.max_freeze_count,
             u.name AS trainer_name
      FROM memberships m
      LEFT JOIN clients c ON c.sync_uuid = m.client_uuid
      LEFT JOIN membership_plans p ON p.sync_uuid = m.membership_plan_uuid
      LEFT JOIN users u ON u.sync_uuid = m.trainer_uuid
      $whereSql
      ORDER BY m.created_at DESC
      LIMIT ? OFFSET ?
    ''', args);
  }

  Future<void> updateMembershipStatus({
    required String membershipUuid,
    required String status,
  }) async {
    final rows = await db.db.query('memberships', where: 'sync_uuid = ?', whereArgs: [membershipUuid], limit: 1);
    if (rows.isEmpty) throw Exception('الاشتراك غير موجود.');
    final row = rows.first;
    final newVersion = ((row['sync_version'] as num?)?.toInt() ?? 1) + 1;
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branchUuid = row['branch_uuid']?.toString();

    await db.atomic<void>((txn) async {
      await txn.update(
        'memberships',
        {'status': status, 'sync_version': newVersion, 'updated_at': nowIso},
        where: 'sync_uuid = ?',
        whereArgs: [membershipUuid],
      );
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'membership',
          entityUuid: membershipUuid,
          priority: 50,
          originNode: origin,
          branchUuid: branchUuid,
          changedFields: ['status'],
          payload: {
            'sync_uuid': membershipUuid,
            'sync_version': newVersion,
            'attributes': {'status': status},
            'foreign_uuids': {'branch_id': branchUuid, 'client_id': row['client_uuid']},
            'created_at': row['created_at'] ?? nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'memberships'});
  }

  Future<List<Map<String, Object?>>> listCategories() =>
      db.db.query('membership_categories', orderBy: 'name ASC');

  Future<void> saveCategory({String? uuid, required String name, String? code}) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final isNew = uuid == null || uuid.isEmpty;
    final targetUuid = isNew ? _uuid.v4() : uuid;
    var version = 1;
    var createdAt = nowIso;
    if (!isNew) {
      final ex = await db.db.query('membership_categories', where: 'sync_uuid = ?', whereArgs: [targetUuid], limit: 1);
      if (ex.isNotEmpty) {
        version = ((ex.first['sync_version'] as num?)?.toInt() ?? 1) + 1;
        createdAt = (ex.first['created_at'] ?? nowIso).toString();
      }
    }
    final cleanCode = (code != null && code.trim().isNotEmpty) ? code.trim() : 'CAT-${_randomCode(4)}';

    await db.atomic<void>((txn) async {
      if (isNew) {
        await txn.insert('membership_categories', {
          'sync_uuid': targetUuid,
          'sync_version': version,
          'name': name.trim(),
          'code': cleanCode,
          'created_at': createdAt,
          'updated_at': nowIso,
        });
      } else {
        await txn.update(
          'membership_categories',
          {'name': name.trim(), 'code': cleanCode, 'sync_version': version, 'updated_at': nowIso},
          where: 'sync_uuid = ?',
          whereArgs: [targetUuid],
        );
      }
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'membership_category',
          entityUuid: targetUuid,
          priority: 20,
          originNode: origin,
          payload: {
            'sync_uuid': targetUuid,
            'sync_version': version,
            'attributes': {'name': name.trim(), 'code': cleanCode},
            'foreign_uuids': <String, dynamic>{},
            'created_at': createdAt,
            'updated_at': nowIso,
          });
    }, notifyTables: {'membership_categories'});
  }

  Future<List<Map<String, Object?>>> listAllPlans() => db.db.rawQuery('''
        SELECT p.*, mc.name AS category_name
        FROM membership_plans p
        LEFT JOIN membership_categories mc ON mc.sync_uuid = p.membership_category_uuid
        ORDER BY p.is_active DESC, p.name ASC
      ''');

  Future<void> savePlan({
    String? uuid,
    required String name,
    required int durationDays,
    required double price,
    String? categoryUuid,
    bool isActive = true,
    bool canFreeze = true,
    int maxFreezeDays = 0,
    int maxFreezeCount = 0,
    bool hasLimitedSessions = false,
    int sessionsCount = 0,
    int invitationLimit = 0,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final isNew = uuid == null || uuid.isEmpty;
    final targetUuid = isNew ? _uuid.v4() : uuid;
    var version = 1;
    var createdAt = nowIso;
    if (!isNew) {
      final ex = await db.db.query('membership_plans', where: 'sync_uuid = ?', whereArgs: [targetUuid], limit: 1);
      if (ex.isNotEmpty) {
        version = ((ex.first['sync_version'] as num?)?.toInt() ?? 1) + 1;
        createdAt = (ex.first['created_at'] ?? nowIso).toString();
      }
    }

    await db.atomic<void>((txn) async {
      final data = {
        'membership_category_uuid': categoryUuid?.isNotEmpty == true ? categoryUuid : null,
        'name': name.trim(),
        'duration_days': durationDays,
        'price': price,
        'is_active': isActive ? 1 : 0,
        'can_freeze': canFreeze ? 1 : 0,
        'max_freeze_days': maxFreezeDays,
        'max_freeze_count': maxFreezeCount,
        'has_limited_sessions': hasLimitedSessions ? 1 : 0,
        'sessions_count': sessionsCount,
        'invitation_limit': invitationLimit,
        'sync_version': version,
        'updated_at': nowIso,
      };
      if (isNew) {
        await txn.insert('membership_plans', {
          'sync_uuid': targetUuid,
          'created_at': createdAt,
          ...data,
        });
      } else {
        await txn.update('membership_plans', data, where: 'sync_uuid = ?', whereArgs: [targetUuid]);
      }
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'membership_plan',
          entityUuid: targetUuid,
          priority: 25,
          originNode: origin,
          payload: {
            'sync_uuid': targetUuid,
            'sync_version': version,
            'attributes': {
              'name': name.trim(),
              'duration_days': durationDays,
              'price': price,
              'is_active': isActive,
              'can_freeze': canFreeze,
              'max_freeze_days': maxFreezeDays,
              'max_freeze_count': maxFreezeCount,
              'has_limited_sessions': hasLimitedSessions,
              'sessions_count': sessionsCount,
              'invitation_limit': invitationLimit,
            },
            'foreign_uuids': {
              if (categoryUuid != null && categoryUuid.isNotEmpty) 'membership_category_id': categoryUuid,
            },
            'created_at': createdAt,
            'updated_at': nowIso,
          });
    }, notifyTables: {'membership_plans'});
  }

  Future<List<Map<String, Object?>>> listFreezes({int limit = 100}) => db.db.rawQuery('''
        SELECT f.*, m.code AS membership_code, c.full_name AS client_name, c.phone AS client_phone
        FROM membership_freezes f
        LEFT JOIN memberships m ON m.sync_uuid = f.membership_uuid
        LEFT JOIN clients c ON c.sync_uuid = m.client_uuid
        ORDER BY f.created_at DESC
        LIMIT ?
      ''', [limit]);

  Future<void> createFreeze({
    required String membershipUuid,
    required String fromDateIso,
    required String toDateIso,
    String? notes,
    bool approveImmediately = true,
  }) async {
    final memRows = await db.db.query('memberships', where: 'sync_uuid = ?', whereArgs: [membershipUuid], limit: 1);
    if (memRows.isEmpty) throw Exception('الاشتراك غير موجود.');
    final mem = memRows.first;

    final from = DateTime.parse(fromDateIso);
    final to = DateTime.parse(toDateIso);
    final days = to.difference(from).inDays + 1;
    if (days <= 0) throw Exception('تاريخ نهاية التجميد يجب أن يكون بعد تاريخ البداية.');

    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branchUuid = mem['branch_uuid']?.toString();
    final freezeUuid = _uuid.v4();

    final currentAdj = DateTime.tryParse((mem['adjusted_end_date'] ?? mem['end_date']).toString()) ?? DateTime.now();
    final newAdj = approveImmediately
        ? currentAdj.add(Duration(days: days)).toIso8601String().substring(0, 10)
        : currentAdj.toIso8601String().substring(0, 10);
    final newMemVersion = ((mem['sync_version'] as num?)?.toInt() ?? 1) + 1;

    await db.atomic<void>((txn) async {
      await txn.insert('membership_freezes', {
        'sync_uuid': freezeUuid,
        'sync_version': 1,
        'branch_uuid': branchUuid,
        'membership_uuid': membershipUuid,
        'from_date': fromDateIso,
        'to_date': toDateIso,
        'days': days,
        'is_approved': approveImmediately ? 1 : 0,
        'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
        'created_at': nowIso,
        'updated_at': nowIso,
      });

      if (approveImmediately) {
        await txn.update(
          'memberships',
          {
            'adjusted_end_date': newAdj,
            'sync_version': newMemVersion,
            'updated_at': nowIso,
          },
          where: 'sync_uuid = ?',
          whereArgs: [membershipUuid],
        );
      }

      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'membership_freeze',
          entityUuid: freezeUuid,
          priority: 60,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': freezeUuid,
            'sync_version': 1,
            'attributes': {
              'from_date': fromDateIso,
              'to_date': toDateIso,
              'days': days,
              'is_approved': approveImmediately,
              if (notes?.trim().isNotEmpty == true) 'notes': notes!.trim(),
            },
            'foreign_uuids': {
              'branch_id': branchUuid,
              'membership_id': membershipUuid,
            },
            'created_at': nowIso,
            'updated_at': nowIso,
          });
      if (approveImmediately) {
        await db.enqueueInTxn(txn,
            entityType: 'membership',
            entityUuid: membershipUuid,
            priority: 50,
            originNode: origin,
            branchUuid: branchUuid,
            changedFields: ['adjusted_end_date'],
            payload: {
              'sync_uuid': membershipUuid,
              'sync_version': newMemVersion,
              'attributes': {'adjusted_end_date': newAdj},
              'foreign_uuids': {'branch_id': branchUuid, 'client_id': mem['client_uuid']},
              'created_at': mem['created_at'] ?? nowIso,
              'updated_at': nowIso,
            });
      }
    }, notifyTables: {'membership_freezes', 'memberships'});
  }

  Future<void> approveFreeze(String freezeUuid) async {
    final rows = await db.db.query('membership_freezes', where: 'sync_uuid = ?', whereArgs: [freezeUuid], limit: 1);
    if (rows.isEmpty) return;
    final f = rows.first;
    if ((f['is_approved'] as num?)?.toInt() == 1) return;

    final memUuid = f['membership_uuid'].toString();
    final memRows = await db.db.query('memberships', where: 'sync_uuid = ?', whereArgs: [memUuid], limit: 1);
    if (memRows.isEmpty) return;
    final mem = memRows.first;
    final days = (f['days'] as num?)?.toInt() ?? 1;
    final currentAdj = DateTime.tryParse((mem['adjusted_end_date'] ?? mem['end_date']).toString()) ?? DateTime.now();
    final newAdj = currentAdj.add(Duration(days: days)).toIso8601String().substring(0, 10);

    final nowIso = DateTime.now().toIso8601String();
    final fVer = ((f['sync_version'] as num?)?.toInt() ?? 1) + 1;
    final mVer = ((mem['sync_version'] as num?)?.toInt() ?? 1) + 1;
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branchUuid = f['branch_uuid']?.toString();

    await db.atomic<void>((txn) async {
      await txn.update(
        'membership_freezes',
        {'is_approved': 1, 'sync_version': fVer, 'updated_at': nowIso},
        where: 'sync_uuid = ?',
        whereArgs: [freezeUuid],
      );
      await txn.update(
        'memberships',
        {'adjusted_end_date': newAdj, 'sync_version': mVer, 'updated_at': nowIso},
        where: 'sync_uuid = ?',
        whereArgs: [memUuid],
      );
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'membership_freeze',
          entityUuid: freezeUuid,
          priority: 60,
          originNode: origin,
          branchUuid: branchUuid,
          changedFields: ['is_approved'],
          payload: {
            'sync_uuid': freezeUuid,
            'sync_version': fVer,
            'attributes': {'is_approved': true},
            'foreign_uuids': {'branch_id': branchUuid, 'membership_id': memUuid},
            'created_at': f['created_at'] ?? nowIso,
            'updated_at': nowIso,
          });
      await db.enqueueInTxn(txn,
          entityType: 'membership',
          entityUuid: memUuid,
          priority: 50,
          originNode: origin,
          branchUuid: branchUuid,
          changedFields: ['adjusted_end_date'],
          payload: {
            'sync_uuid': memUuid,
            'sync_version': mVer,
            'attributes': {'adjusted_end_date': newAdj},
            'foreign_uuids': {'branch_id': branchUuid, 'client_id': mem['client_uuid']},
            'created_at': mem['created_at'] ?? nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'membership_freezes', 'memberships'});
  }

  Future<List<Map<String, Object?>>> listInvitations({String query = '', int limit = 100}) {
    final q = query.trim();
    if (q.isEmpty) {
      return db.db.rawQuery('''
        SELECT i.*, m.code AS membership_code, c.full_name AS client_name
        FROM invitations i
        LEFT JOIN memberships m ON m.sync_uuid = i.membership_uuid
        LEFT JOIN clients c ON c.sync_uuid = m.client_uuid
        ORDER BY i.created_at DESC
        LIMIT ?
      ''', [limit]);
    }
    return db.db.rawQuery('''
      SELECT i.*, m.code AS membership_code, c.full_name AS client_name
      FROM invitations i
      LEFT JOIN memberships m ON m.sync_uuid = i.membership_uuid
      LEFT JOIN clients c ON c.sync_uuid = m.client_uuid
      WHERE i.code LIKE ? OR c.full_name LIKE ? OR i.used_by_name LIKE ?
      ORDER BY i.created_at DESC
      LIMIT ?
    ''', ['%$q%', '%$q%', '%$q%', limit]);
  }

  Future<String> createInvitation({
    required String membershipUuid,
    String? guestName,
    String? guestNationalId,
  }) async {
    final memRows = await db.db.query('memberships', where: 'sync_uuid = ?', whereArgs: [membershipUuid], limit: 1);
    if (memRows.isEmpty) throw Exception('الاشتراك غير موجود.');
    final mem = memRows.first;
    final limit = (mem['invitation_limit'] as num?)?.toInt() ?? 0;
    final existing = await db.db.query('invitations', where: 'membership_uuid = ?', whereArgs: [membershipUuid]);
    if (limit > 0 && existing.length >= limit) {
      throw Exception('تم استهلاك الحد الأقصى للدعوات ($limit) لهذا الاشتراك.');
    }

    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branchUuid = mem['branch_uuid']?.toString();
    final invUuid = _uuid.v4();
    final invCode = 'INV-${_randomCode(6)}';
    final usedNow = guestName != null && guestName.trim().isNotEmpty;

    await db.atomic<void>((txn) async {
      await txn.insert('invitations', {
        'sync_uuid': invUuid,
        'sync_version': 1,
        'branch_uuid': branchUuid,
        'membership_uuid': membershipUuid,
        'code': invCode,
        'status': usedNow ? 'used' : 'pending',
        'used_by_name': usedNow ? guestName.trim() : null,
        'used_by_national_id': guestNationalId?.trim().isNotEmpty == true ? guestNationalId!.trim() : null,
        'used_at': usedNow ? nowIso : null,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'invitation',
          entityUuid: invUuid,
          priority: 65,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': invUuid,
            'sync_version': 1,
            'attributes': {
              'code': invCode,
              'status': usedNow ? 'used' : 'pending',
              if (usedNow) 'used_by_name': guestName.trim(),
              if (guestNationalId?.trim().isNotEmpty == true) 'used_by_national_id': guestNationalId!.trim(),
              if (usedNow) 'used_at': nowIso,
            },
            'foreign_uuids': {
              'branch_id': branchUuid,
              'membership_id': membershipUuid,
            },
            'created_at': nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'invitations'});
    return invCode;
  }

  Future<void> markInvitationUsed({
    required String invitationUuid,
    required String guestName,
    String? guestNationalId,
  }) async {
    final rows = await db.db.query('invitations', where: 'sync_uuid = ?', whereArgs: [invitationUuid], limit: 1);
    if (rows.isEmpty) return;
    final inv = rows.first;
    final nowIso = DateTime.now().toIso8601String();
    final ver = ((inv['sync_version'] as num?)?.toInt() ?? 1) + 1;
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branchUuid = inv['branch_uuid']?.toString();

    await db.atomic<void>((txn) async {
      await txn.update(
        'invitations',
        {
          'status': 'used',
          'used_by_name': guestName.trim(),
          'used_by_national_id': guestNationalId?.trim().isNotEmpty == true ? guestNationalId!.trim() : null,
          'used_at': nowIso,
          'sync_version': ver,
          'updated_at': nowIso,
        },
        where: 'sync_uuid = ?',
        whereArgs: [invitationUuid],
      );
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'invitation',
          entityUuid: invitationUuid,
          priority: 65,
          originNode: origin,
          branchUuid: branchUuid,
          changedFields: ['status', 'used_by_name', 'used_by_national_id', 'used_at'],
          payload: {
            'sync_uuid': invitationUuid,
            'sync_version': ver,
            'attributes': {
              'status': 'used',
              'used_by_name': guestName.trim(),
              if (guestNationalId?.trim().isNotEmpty == true) 'used_by_national_id': guestNationalId!.trim(),
              'used_at': nowIso,
            },
            'foreign_uuids': {
              'branch_id': branchUuid,
              'membership_id': inv['membership_uuid'],
            },
            'created_at': inv['created_at'] ?? nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'invitations'});
  }

  Future<List<Map<String, Object?>>> listLeads({String? status, String query = '', int limit = 100}) {
    final where = <String>[];
    final args = <Object?>[];
    if (status != null && status.isNotEmpty && status != 'all') {
      where.add('status = ?');
      args.add(status);
    }
    final q = query.trim();
    if (q.isNotEmpty) {
      where.add('(full_name LIKE ? OR phone LIKE ?)');
      args.addAll(['%$q%', '%$q%']);
    }
    final whereSql = where.isEmpty ? null : where.join(' AND ');
    return db.db.query('leads', where: whereSql, whereArgs: args, orderBy: 'created_at DESC', limit: limit);
  }

  Future<void> saveLead({
    String? uuid,
    required String fullName,
    required String phone,
    String status = 'new',
    String? source,
    String? notes,
    String? nextFollowUpDate,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branches = await db.db.query('branches', limit: 1);
    final branchUuid = branches.isNotEmpty ? branches.first['sync_uuid']?.toString() : null;
    final isNew = uuid == null || uuid.isEmpty;
    final targetUuid = isNew ? _uuid.v4() : uuid;
    var version = 1;
    var createdAt = nowIso;
    if (!isNew) {
      final ex = await db.db.query('leads', where: 'sync_uuid = ?', whereArgs: [targetUuid], limit: 1);
      if (ex.isNotEmpty) {
        version = ((ex.first['sync_version'] as num?)?.toInt() ?? 1) + 1;
        createdAt = (ex.first['created_at'] ?? nowIso).toString();
      }
    }

    await db.atomic<void>((txn) async {
      final data = {
        'branch_uuid': branchUuid,
        'full_name': fullName.trim(),
        'phone': phone.trim(),
        'status': status,
        'source': source?.trim().isNotEmpty == true ? source!.trim() : null,
        'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
        'next_follow_up_date': nextFollowUpDate?.trim().isNotEmpty == true ? nextFollowUpDate!.trim() : null,
        'sync_version': version,
        'updated_at': nowIso,
      };
      if (isNew) {
        await txn.insert('leads', {'sync_uuid': targetUuid, 'created_at': createdAt, ...data});
      } else {
        await txn.update('leads', data, where: 'sync_uuid = ?', whereArgs: [targetUuid]);
      }
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'lead',
          entityUuid: targetUuid,
          priority: 70,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': targetUuid,
            'sync_version': version,
            'attributes': {
              'full_name': fullName.trim(),
              'phone': phone.trim(),
              'status': status,
              if (source?.trim().isNotEmpty == true) 'source': source!.trim(),
              if (notes?.trim().isNotEmpty == true) 'notes': notes!.trim(),
              if (nextFollowUpDate?.trim().isNotEmpty == true) 'next_follow_up_date': nextFollowUpDate!.trim(),
            },
            'foreign_uuids': {'branch_id': branchUuid},
            'created_at': createdAt,
            'updated_at': nowIso,
          });
    }, notifyTables: {'leads'});
  }

  Future<List<Map<String, Object?>>> listCheckIns({String query = '', String? dateIso, int limit = 30, int offset = 0}) {
    final where = <String>[];
    final args = <Object?>[];
    if (dateIso != null && dateIso.isNotEmpty) {
      where.add('substr(ci.check_in_time, 1, 10) = ?');
      args.add(dateIso);
    }
    final q = query.trim();
    if (q.isNotEmpty) {
      where.add('(c.full_name LIKE ? OR c.code LIKE ? OR c.phone LIKE ?)');
      args.addAll(['%$q%', '%$q%', '%$q%']);
    }
    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    args.addAll([limit, offset]);
    return db.db.rawQuery('''
      SELECT ci.*, c.full_name, c.code AS client_code, c.phone, m.code AS membership_code, m.adjusted_end_date
      FROM check_ins ci
      LEFT JOIN clients c ON c.sync_uuid = ci.client_uuid
      LEFT JOIN memberships m ON m.sync_uuid = ci.membership_uuid
      $whereSql
      ORDER BY ci.check_in_time DESC
      LIMIT ? OFFSET ?
    ''', args);
  }

  Future<List<Map<String, Object?>>> listExpenseCategories() =>
      db.db.query('expense_categories', orderBy: 'name_ar ASC');

  Future<void> saveExpenseCategory({String? uuid, required String nameAr, required String nameEn}) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final isNew = uuid == null || uuid.isEmpty;
    final targetUuid = isNew ? _uuid.v4() : uuid;
    var version = 1;
    var createdAt = nowIso;
    if (!isNew) {
      final ex = await db.db.query('expense_categories', where: 'sync_uuid = ?', whereArgs: [targetUuid], limit: 1);
      if (ex.isNotEmpty) {
        version = ((ex.first['sync_version'] as num?)?.toInt() ?? 1) + 1;
        createdAt = (ex.first['created_at'] ?? nowIso).toString();
      }
    }

    await db.atomic<void>((txn) async {
      if (isNew) {
        await txn.insert('expense_categories', {
          'sync_uuid': targetUuid,
          'sync_version': version,
          'name_ar': nameAr.trim(),
          'name_en': nameEn.trim().isEmpty ? nameAr.trim() : nameEn.trim(),
          'created_at': createdAt,
          'updated_at': nowIso,
        });
      } else {
        await txn.update(
          'expense_categories',
          {
            'name_ar': nameAr.trim(),
            'name_en': nameEn.trim().isEmpty ? nameAr.trim() : nameEn.trim(),
            'sync_version': version,
            'updated_at': nowIso,
          },
          where: 'sync_uuid = ?',
          whereArgs: [targetUuid],
        );
      }
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'expense_category',
          entityUuid: targetUuid,
          priority: 15,
          originNode: origin,
          payload: {
            'sync_uuid': targetUuid,
            'sync_version': version,
            'attributes': {
              'name_ar': nameAr.trim(),
              'name_en': nameEn.trim().isEmpty ? nameAr.trim() : nameEn.trim(),
            },
            'foreign_uuids': <String, dynamic>{},
            'created_at': createdAt,
            'updated_at': nowIso,
          });
    }, notifyTables: {'expense_categories'});
  }

  // ---------------------------------------------------------------------------
  // Phase 2 Web-Parity Operations (Membership Edit/Transfer, Branches, Settings)
  // ---------------------------------------------------------------------------

  Future<void> updateMembershipFull({
    required String membershipUuid,
    String? planUuid,
    String? trainerUuid,
    required String membershipType,
    required String startDateIso,
    required String endDateIso,
    required String status,
    required double totalPrice,
    required double pricePaid,
    String? notes,
  }) async {
    final rows = await db.db.query('memberships', where: 'sync_uuid = ?', whereArgs: [membershipUuid], limit: 1);
    if (rows.isEmpty) throw Exception('الاشتراك غير موجود.');
    final row = rows.first;
    final remaining = (totalPrice - pricePaid).clamp(0.0, double.infinity);
    final isInst = remaining > 0.01;
    final newVersion = ((row['sync_version'] as num?)?.toInt() ?? 1) + 1;
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branchUuid = row['branch_uuid']?.toString();

    await db.atomic<void>((txn) async {
      await txn.update(
        'memberships',
        {
          if (planUuid != null && planUuid.isNotEmpty) 'membership_plan_uuid': planUuid,
          'trainer_uuid': trainerUuid?.isNotEmpty == true ? trainerUuid : null,
          'membership_type': membershipType,
          'start_date': startDateIso,
          'end_date': endDateIso,
          'adjusted_end_date': endDateIso,
          'status': status,
          'total_price': totalPrice,
          'price_paid': pricePaid,
          'remaining_amount': remaining,
          'is_installment': isInst ? 1 : 0,
          'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
          'sync_version': newVersion,
          'updated_at': nowIso,
        },
        where: 'sync_uuid = ?',
        whereArgs: [membershipUuid],
      );
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'membership',
          entityUuid: membershipUuid,
          priority: 50,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': membershipUuid,
            'sync_version': newVersion,
            'attributes': {
              'membership_type': membershipType,
              'start_date': startDateIso,
              'end_date': endDateIso,
              'adjusted_end_date': endDateIso,
              'status': status,
              'total_price': totalPrice,
              'price_paid': pricePaid,
              'remaining_amount': remaining,
              'is_installment': isInst,
              'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
            },
            'foreign_uuids': {
              'branch_id': branchUuid,
              'client_id': row['client_uuid'],
              if (trainerUuid?.isNotEmpty == true) 'trainer_id': trainerUuid,
              if (planUuid != null && planUuid.isNotEmpty) 'membership_plan_id': planUuid,
            },
            'created_at': row['created_at'] ?? nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'memberships'});
  }

  /// Transfer an active membership to another client, carrying remaining days & paid credit.
  Future<String> transferMembership({
    required String sourceMembershipUuid,
    required String targetClientUuid,
    String? notes,
  }) async {
    final rows = await db.db.query('memberships', where: 'sync_uuid = ?', whereArgs: [sourceMembershipUuid], limit: 1);
    if (rows.isEmpty) throw Exception('الاشتراك غير موجود.');
    final src = rows.first;
    if (src['client_uuid']?.toString() == targetClientUuid) {
      throw Exception('لا يمكن تحويل الاشتراك لنفس العضو.');
    }

    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final todayStr = nowIso.substring(0, 10);
    final srcEnd = DateTime.tryParse((src['adjusted_end_date'] ?? src['end_date']).toString()) ?? now;
    final remainingDays = srcEnd.difference(now).inDays.clamp(1, 3650);
    final newEndStr = now.add(Duration(days: remainingDays)).toIso8601String().substring(0, 10);

    final newUuid = _uuid.v4();
    final newCode = _randomCode(8);
    final srcVersion = ((src['sync_version'] as num?)?.toInt() ?? 1) + 1;
    final branchUuid = src['branch_uuid']?.toString();
    final credit = (src['price_paid'] as num?)?.toDouble() ?? 0.0;
    final total = (src['total_price'] as num?)?.toDouble() ?? 0.0;
    final rem = (src['remaining_amount'] as num?)?.toDouble() ?? 0.0;

    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';

    await db.atomic<void>((txn) async {
      await txn.update(
        'memberships',
        {'status': 'transferred', 'sync_version': srcVersion, 'updated_at': nowIso},
        where: 'sync_uuid = ?',
        whereArgs: [sourceMembershipUuid],
      );
      await txn.insert('memberships', {
        'sync_uuid': newUuid,
        'sync_version': 1,
        'branch_uuid': branchUuid,
        'client_uuid': targetClientUuid,
        'trainer_uuid': src['trainer_uuid'],
        'membership_category_uuid': src['membership_category_uuid'],
        'membership_plan_uuid': src['membership_plan_uuid'],
        'transferred_from_membership_uuid': sourceMembershipUuid,
        'code': newCode,
        'start_date': todayStr,
        'end_date': newEndStr,
        'adjusted_end_date': newEndStr,
        'total_price': total,
        'price_paid': credit,
        'remaining_amount': rem,
        'transferred_credit_amount': credit,
        'is_installment': rem > 0.01 ? 1 : 0,
        'status': 'active',
        'membership_type': src['membership_type'] ?? 'mix',
        'payment_method': src['payment_method'] ?? 1,
        'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : 'محوّل من ${src['code']}',
        'created_at': nowIso,
        'updated_at': nowIso,
      });

      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'membership',
          entityUuid: sourceMembershipUuid,
          priority: 50,
          originNode: origin,
          branchUuid: branchUuid,
          changedFields: ['status'],
          payload: {
            'sync_uuid': sourceMembershipUuid,
            'sync_version': srcVersion,
            'attributes': {'status': 'transferred'},
            'foreign_uuids': {'branch_id': branchUuid, 'client_id': src['client_uuid']},
            'created_at': src['created_at'] ?? nowIso,
            'updated_at': nowIso,
          });
      await db.enqueueInTxn(txn,
          entityType: 'membership',
          entityUuid: newUuid,
          priority: 51,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': newUuid,
            'sync_version': 1,
            'attributes': {
              'code': newCode,
              'start_date': todayStr,
              'end_date': newEndStr,
              'adjusted_end_date': newEndStr,
              'total_price': total,
              'price_paid': credit,
              'remaining_amount': rem,
              'transferred_credit_amount': credit,
              'is_installment': rem > 0.01,
              'status': 'active',
              'membership_type': src['membership_type'] ?? 'mix',
              'payment_method': src['payment_method'] ?? 1,
              'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : 'محوّل من ${src['code']}',
            },
            'foreign_uuids': {
              'branch_id': branchUuid,
              'client_id': targetClientUuid,
              if (src['trainer_uuid'] != null) 'trainer_id': src['trainer_uuid'],
              if (src['membership_category_uuid'] != null) 'membership_category_id': src['membership_category_uuid'],
              if (src['membership_plan_uuid'] != null) 'membership_plan_id': src['membership_plan_uuid'],
              'transferred_from_membership_id': sourceMembershipUuid,
            },
            'created_at': nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'memberships'});
    return newCode;
  }

  Future<List<Map<String, Object?>>> listAllBranches() =>
      db.db.query('branches', orderBy: 'is_active DESC, name ASC');

  Future<Map<String, Object?>?> getActiveBranch() async {
    final activeUuid = await _activeBranchScopeUuid();
    if (activeUuid != null && activeUuid.isNotEmpty) {
      final rows = await db.db.query('branches', where: 'sync_uuid = ?', whereArgs: [activeUuid], limit: 1);
      if (rows.isNotEmpty) return rows.first;
    }
    final rows = await db.db.query('branches', orderBy: 'is_active DESC, id ASC', limit: 1);
    return rows.isNotEmpty ? rows.first : null;
  }

  Future<void> updateBranchDailyCheckinLimit(String branchUuid, int limit) async {
    final rows = await db.db.query('branches', where: 'sync_uuid = ?', whereArgs: [branchUuid], limit: 1);
    if (rows.isEmpty) return;
    final b = rows.first;
    await saveBranch(
      uuid: branchUuid,
      name: (b['name'] ?? '').toString(),
      code: b['code']?.toString(),
      address: b['address']?.toString(),
      phone: b['phone']?.toString(),
      capacity: (b['capacity'] as num?)?.toInt() ?? 140,
      dailyCheckinLimit: limit.clamp(1, 100),
      isActive: ((b['is_active'] as num?)?.toInt() ?? 1) != 0,
    );
  }

  Future<void> saveBranch({
    String? uuid,
    required String name,
    String? code,
    String? address,
    String? phone,
    int capacity = 140,
    int dailyCheckinLimit = 1,
    bool isActive = true,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final isNew = uuid == null || uuid.isEmpty;
    final targetUuid = isNew ? _uuid.v4() : uuid;
    var shouldInsert = isNew;
    var version = 1;
    var createdAt = nowIso;
    if (!isNew) {
      final ex = await db.db.query('branches', where: 'sync_uuid = ?', whereArgs: [targetUuid], limit: 1);
      if (ex.isNotEmpty) {
        version = ((ex.first['sync_version'] as num?)?.toInt() ?? 1) + 1;
        createdAt = (ex.first['created_at'] ?? nowIso).toString();
      } else {
        shouldInsert = true;
      }
    }
    final cleanCode = (code != null && code.trim().isNotEmpty) ? code.trim() : 'BR-${_randomCode(4)}';

    await db.atomic<void>((txn) async {
      final data = {
        'name': name.trim(),
        'code': cleanCode,
        'address': address?.trim().isNotEmpty == true ? address!.trim() : null,
        'phone': phone?.trim().isNotEmpty == true ? phone!.trim() : null,
        'capacity': capacity,
        'daily_checkin_limit': dailyCheckinLimit.clamp(1, 100),
        'is_active': isActive ? 1 : 0,
        'sync_version': version,
        'updated_at': nowIso,
      };
      if (shouldInsert) {
        await txn.insert('branches', {'sync_uuid': targetUuid, 'created_at': createdAt, ...data});
      } else {
        await txn.update('branches', data, where: 'sync_uuid = ?', whereArgs: [targetUuid]);
      }
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'branch',
          entityUuid: targetUuid,
          priority: 10,
          originNode: origin,
          payload: {
            'sync_uuid': targetUuid,
            'sync_version': version,
            'attributes': {
              'name': name.trim(),
              'code': cleanCode,
              'address': address?.trim().isNotEmpty == true ? address!.trim() : null,
              'phone': phone?.trim().isNotEmpty == true ? phone!.trim() : null,
              'capacity': capacity,
              'daily_checkin_limit': dailyCheckinLimit.clamp(1, 100),
              'is_active': isActive,
            },
            'foreign_uuids': <String, dynamic>{},
            'created_at': createdAt,
            'updated_at': nowIso,
          });
    }, notifyTables: {'branches'});
  }

  Future<Map<String, Object?>?> getSettings() async {
    final rows = await db.db.query('settings', limit: 1);
    return rows.isNotEmpty ? rows.first : null;
  }

  Future<void> saveSettings({
    required String brandColor,
    required String floorDisplayStyle,
    String? contactInfo,
    String? workingHours,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';

    final existing = await getSettings();
    final isNew = existing == null;
    final targetUuid = isNew ? _uuid.v4() : existing['sync_uuid'].toString();
    final version = isNew ? 1 : (((existing['sync_version'] as num?)?.toInt() ?? 1) + 1);
    final createdAt = isNew ? nowIso : (existing['created_at'] ?? nowIso).toString();

    await db.atomic<void>((txn) async {
      final data = {
        'brand_color': brandColor.trim(),
        'floor_display_style': floorDisplayStyle,
        'contact_info': contactInfo?.trim().isNotEmpty == true ? contactInfo!.trim() : null,
        'working_hours': workingHours?.trim().isNotEmpty == true ? workingHours!.trim() : null,
        'sync_version': version,
        'updated_at': nowIso,
      };
      if (isNew) {
        await txn.insert('settings', {'sync_uuid': targetUuid, 'created_at': createdAt, ...data});
      } else {
        await txn.update('settings', data, where: 'sync_uuid = ?', whereArgs: [targetUuid]);
      }
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'setting',
          entityUuid: targetUuid,
          priority: 12,
          originNode: origin,
          payload: {
            'sync_uuid': targetUuid,
            'sync_version': version,
            'attributes': {
              'brand_color': brandColor.trim(),
              'floor_display_style': floorDisplayStyle,
              'contact_info': contactInfo?.trim().isNotEmpty == true ? contactInfo!.trim() : null,
              'working_hours': workingHours?.trim().isNotEmpty == true ? workingHours!.trim() : null,
            },
            'foreign_uuids': <String, dynamic>{},
            'created_at': createdAt,
            'updated_at': nowIso,
          });
    }, notifyTables: {'settings'});
    await db.setState('brand_color', brandColor.trim());
  }

  // ---------------------------------------------------------------------------
  // Phase 3 Web-Parity Operations (Team, HR: Attendance/Vacations/Advances/
  // Penalties, and Payroll & Commissions Reports)
  // ---------------------------------------------------------------------------

  Future<List<Map<String, Object?>>> listTeamUsers({
    String roleGroup = 'all',
    String query = '',
    String? branchUuid,
  }) async {
    final activeBranch = await _activeBranchScopeUuid();
    final effectiveBranch = (activeBranch != null && activeBranch.isNotEmpty) ? activeBranch : branchUuid;
    final rows = (effectiveBranch != null && effectiveBranch.isNotEmpty)
        ? await db.db.query('users', where: 'branch_uuid = ?', whereArgs: [effectiveBranch], orderBy: 'is_active DESC, name ASC')
        : await db.db.query('users', orderBy: 'is_active DESC, name ASC');
    final q = query.trim().toLowerCase();
    return rows.where((u) {
      if (q.isNotEmpty) {
        final name = (u['name'] ?? '').toString().toLowerCase();
        final phone = (u['phone'] ?? '').toString().toLowerCase();
        final email = (u['email'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !phone.contains(q) && !email.contains(q)) return false;
      }
      if (roleGroup == 'all') return true;
      final roles = _parseRoleNames(u['role_names']);
      final allowed = _roleGroups[roleGroup];
      if (allowed != null) {
        return roles.any(allowed.contains);
      }
      return roles.contains(roleGroup.toLowerCase());
    }).toList();
  }

  Future<void> saveTeamUser({
    String? uuid,
    required String name,
    String? phone,
    String? email,
    required String roleName,
    double salary = 0,
    String? branchUuid,
    bool isActive = true,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';

    var effectiveBranch = branchUuid;
    if (effectiveBranch == null || effectiveBranch.isEmpty) {
      effectiveBranch = await _activeBranchScopeUuid();
    }
    if (effectiveBranch == null || effectiveBranch.isEmpty) {
      final branches = await db.db.query('branches', limit: 1);
      effectiveBranch = branches.isNotEmpty ? branches.first['sync_uuid']?.toString() : null;
    }

    final isNew = uuid == null || uuid.isEmpty;
    final targetUuid = isNew ? _uuid.v4() : uuid;
    var version = 1;
    var createdAt = nowIso;
    if (!isNew) {
      final ex = await db.db.query('users', where: 'sync_uuid = ?', whereArgs: [targetUuid], limit: 1);
      if (ex.isNotEmpty) {
        version = ((ex.first['sync_version'] as num?)?.toInt() ?? 1) + 1;
        createdAt = (ex.first['created_at'] ?? nowIso).toString();
      }
    }
    final rolesJson = '["$roleName"]';

    await db.atomic<void>((txn) async {
      final data = {
        'branch_uuid': effectiveBranch,
        'name': name.trim(),
        'phone': phone?.trim().isNotEmpty == true ? phone!.trim() : null,
        'email': email?.trim().isNotEmpty == true ? email!.trim() : null,
        'role_names': rolesJson,
        'salary': salary,
        'is_active': isActive ? 1 : 0,
        'sync_version': version,
        'updated_at': nowIso,
      };
      if (isNew) {
        await txn.insert('users', {'sync_uuid': targetUuid, 'created_at': createdAt, ...data});
      } else {
        await txn.update('users', data, where: 'sync_uuid = ?', whereArgs: [targetUuid]);
      }
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'user',
          entityUuid: targetUuid,
          priority: 18,
          originNode: origin,
          branchUuid: effectiveBranch,
          payload: {
            'sync_uuid': targetUuid,
            'sync_version': version,
            'attributes': {
              'name': name.trim(),
              if (phone?.trim().isNotEmpty == true) 'phone': phone!.trim(),
              if (email?.trim().isNotEmpty == true) 'email': email!.trim(),
              'salary': salary,
              'is_active': isActive,
            },
            'foreign_uuids': {if (effectiveBranch != null) 'branch_id': effectiveBranch},
            'created_at': createdAt,
            'updated_at': nowIso,
          });
    }, notifyTables: {'users'});
  }

  Future<List<Map<String, Object?>>> listStaffAttendances({String? dateIso, int limit = 100}) {
    final where = (dateIso != null && dateIso.isNotEmpty) ? 'WHERE substr(a.check_in, 1, 10) = ?' : '';
    final args = <Object?>[if (dateIso != null && dateIso.isNotEmpty) dateIso, limit];
    return db.db.rawQuery('''
      SELECT a.*, u.name AS user_name
      FROM attendances a
      LEFT JOIN users u ON u.sync_uuid = a.user_uuid
      $where
      ORDER BY a.created_at DESC
      LIMIT ?
    ''', args);
  }

  Future<void> staffCheckIn({required String userUuid, String? notes}) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branches = await db.db.query('branches', limit: 1);
    final branchUuid = branches.isNotEmpty ? branches.first['sync_uuid']?.toString() : null;
    final attUuid = _uuid.v4();

    await db.atomic<void>((txn) async {
      await txn.insert('attendances', {
        'sync_uuid': attUuid,
        'sync_version': 1,
        'branch_uuid': branchUuid,
        'user_uuid': userUuid,
        'check_in': nowIso,
        'status': 'present',
        'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'attendance',
          entityUuid: attUuid,
          priority: 86,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': attUuid,
            'sync_version': 1,
            'attributes': {
              'check_in': nowIso,
              'status': 'present',
              if (notes?.trim().isNotEmpty == true) 'notes': notes!.trim(),
            },
            'foreign_uuids': {'branch_id': branchUuid, 'user_id': userUuid},
            'created_at': nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'attendances'});
  }

  Future<void> staffCheckOut(String attendanceUuid) async {
    final rows = await db.db.query('attendances', where: 'sync_uuid = ?', whereArgs: [attendanceUuid], limit: 1);
    if (rows.isEmpty) return;
    final row = rows.first;
    final nowIso = DateTime.now().toIso8601String();
    final newVersion = ((row['sync_version'] as num?)?.toInt() ?? 1) + 1;
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branchUuid = row['branch_uuid']?.toString();

    await db.atomic<void>((txn) async {
      await txn.update(
        'attendances',
        {'check_out': nowIso, 'sync_version': newVersion, 'updated_at': nowIso},
        where: 'sync_uuid = ?',
        whereArgs: [attendanceUuid],
      );
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'attendance',
          entityUuid: attendanceUuid,
          priority: 86,
          originNode: origin,
          branchUuid: branchUuid,
          changedFields: ['check_out'],
          payload: {
            'sync_uuid': attendanceUuid,
            'sync_version': newVersion,
            'attributes': {'check_out': nowIso},
            'foreign_uuids': {'branch_id': branchUuid, 'user_id': row['user_uuid']},
            'created_at': row['created_at'] ?? nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'attendances'});
  }

  Future<List<Map<String, Object?>>> listVacations({int limit = 100}) => db.db.rawQuery('''
        SELECT v.*, u.name AS user_name
        FROM vacations v
        LEFT JOIN users u ON u.sync_uuid = v.user_uuid
        ORDER BY v.created_at DESC
        LIMIT ?
      ''', [limit]);

  Future<void> createVacation({
    required String userUuid,
    required String fromDateIso,
    required String toDateIso,
    String type = 'annual',
    String? reason,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branches = await db.db.query('branches', limit: 1);
    final branchUuid = branches.isNotEmpty ? branches.first['sync_uuid']?.toString() : null;
    final vacUuid = _uuid.v4();

    await db.atomic<void>((txn) async {
      await txn.insert('vacations', {
        'sync_uuid': vacUuid,
        'sync_version': 1,
        'branch_uuid': branchUuid,
        'user_uuid': userUuid,
        'from_date': fromDateIso,
        'to_date': toDateIso,
        'type': type,
        'reason': reason?.trim().isNotEmpty == true ? reason!.trim() : null,
        'status': 'pending',
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'vacation',
          entityUuid: vacUuid,
          priority: 90,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': vacUuid,
            'sync_version': 1,
            'attributes': {
              'from_date': fromDateIso,
              'to_date': toDateIso,
              'type': type,
              if (reason?.trim().isNotEmpty == true) 'reason': reason!.trim(),
              'status': 'pending',
            },
            'foreign_uuids': {'branch_id': branchUuid, 'user_id': userUuid},
            'created_at': nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'vacations'});
  }

  Future<void> updateVacationStatus(String vacUuid, String status) async {
    final rows = await db.db.query('vacations', where: 'sync_uuid = ?', whereArgs: [vacUuid], limit: 1);
    if (rows.isEmpty) return;
    final row = rows.first;
    final nowIso = DateTime.now().toIso8601String();
    final newVersion = ((row['sync_version'] as num?)?.toInt() ?? 1) + 1;
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branchUuid = row['branch_uuid']?.toString();

    await db.atomic<void>((txn) async {
      await txn.update(
        'vacations',
        {'status': status, 'sync_version': newVersion, 'updated_at': nowIso},
        where: 'sync_uuid = ?',
        whereArgs: [vacUuid],
      );
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'vacation',
          entityUuid: vacUuid,
          priority: 90,
          originNode: origin,
          branchUuid: branchUuid,
          changedFields: ['status'],
          payload: {
            'sync_uuid': vacUuid,
            'sync_version': newVersion,
            'attributes': {'status': status},
            'foreign_uuids': {'branch_id': branchUuid, 'user_id': row['user_uuid']},
            'created_at': row['created_at'] ?? nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'vacations'});
  }

  Future<List<Map<String, Object?>>> listCashAdvances({int limit = 100}) => db.db.rawQuery('''
        SELECT ca.*, u.name AS user_name
        FROM cash_advances ca
        LEFT JOIN users u ON u.sync_uuid = ca.user_uuid
        ORDER BY ca.created_at DESC
        LIMIT ?
      ''', [limit]);

  Future<void> createCashAdvance({
    required String userUuid,
    required double amount,
    String? reason,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branches = await db.db.query('branches', limit: 1);
    final branchUuid = branches.isNotEmpty ? branches.first['sync_uuid']?.toString() : null;
    final caUuid = _uuid.v4();

    await db.atomic<void>((txn) async {
      await txn.insert('cash_advances', {
        'sync_uuid': caUuid,
        'sync_version': 1,
        'branch_uuid': branchUuid,
        'user_uuid': userUuid,
        'amount': amount,
        'remaining_amount': amount,
        'reason': reason?.trim().isNotEmpty == true ? reason!.trim() : null,
        'status': 'approved',
        'approved_at': nowIso,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'cash_advance',
          entityUuid: caUuid,
          priority: 92,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': caUuid,
            'sync_version': 1,
            'attributes': {
              'amount': amount,
              'remaining_amount': amount,
              if (reason?.trim().isNotEmpty == true) 'reason': reason!.trim(),
              'status': 'approved',
              'approved_at': nowIso,
            },
            'foreign_uuids': {'branch_id': branchUuid, 'user_id': userUuid},
            'created_at': nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'cash_advances'});
  }

  Future<List<Map<String, Object?>>> listPenalties({int limit = 100}) => db.db.rawQuery('''
        SELECT p.*, u.name AS user_name
        FROM penalties p
        LEFT JOIN users u ON u.sync_uuid = p.user_uuid
        ORDER BY p.date DESC, p.created_at DESC
        LIMIT ?
      ''', [limit]);

  Future<void> createPenalty({
    required String userUuid,
    required double amount,
    required String dateIso,
    String? reason,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branches = await db.db.query('branches', limit: 1);
    final branchUuid = branches.isNotEmpty ? branches.first['sync_uuid']?.toString() : null;
    final penUuid = _uuid.v4();

    await db.atomic<void>((txn) async {
      await txn.insert('penalties', {
        'sync_uuid': penUuid,
        'sync_version': 1,
        'branch_uuid': branchUuid,
        'user_uuid': userUuid,
        'amount': amount,
        'reason': reason?.trim().isNotEmpty == true ? reason!.trim() : null,
        'date': dateIso,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'penalty',
          entityUuid: penUuid,
          priority: 94,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': penUuid,
            'sync_version': 1,
            'attributes': {
              'amount': amount,
              if (reason?.trim().isNotEmpty == true) 'reason': reason!.trim(),
              'date': dateIso,
            },
            'foreign_uuids': {'branch_id': branchUuid, 'user_id': userUuid},
            'created_at': nowIso,
            'updated_at': nowIso,
          });
    }, notifyTables: {'penalties'});
  }

  Future<List<Map<String, dynamic>>> getPayrollReport({required String monthPrefix}) async {
    final users = await db.db.query('users', where: 'is_active = 1', orderBy: 'name ASC');
    final out = <Map<String, dynamic>>[];
    for (final u in users) {
      final uuid = u['sync_uuid'].toString();
      final salary = (u['salary'] as num?)?.toDouble() ?? 0.0;
      final advRow = await db.db.rawQuery(
        "SELECT COALESCE(SUM(amount), 0) AS total FROM cash_advances WHERE user_uuid = ? AND status = 'approved' AND substr(created_at, 1, 7) = ?",
        [uuid, monthPrefix],
      );
      final penRow = await db.db.rawQuery(
        'SELECT COALESCE(SUM(amount), 0) AS total FROM penalties WHERE user_uuid = ? AND substr(date, 1, 7) = ?',
        [uuid, monthPrefix],
      );
      final trainerRow = await db.db.rawQuery(
        'SELECT COUNT(*) AS cnt, COALESCE(SUM(price_paid), 0) AS rev FROM memberships WHERE trainer_uuid = ? AND substr(start_date, 1, 7) = ?',
        [uuid, monthPrefix],
      );
      final adv = (advRow.first['total'] as num?)?.toDouble() ?? 0.0;
      final pen = (penRow.first['total'] as num?)?.toDouble() ?? 0.0;
      final memCount = (trainerRow.first['cnt'] as num?)?.toInt() ?? 0;
      final memRev = (trainerRow.first['rev'] as num?)?.toDouble() ?? 0.0;
      out.add({
        'user_uuid': uuid,
        'name': u['name'],
        'role_names': u['role_names'],
        'salary': salary,
        'advances': adv,
        'penalties': pen,
        'net_salary': (salary - adv - pen).clamp(0.0, double.infinity),
        'trainer_memberships': memCount,
        'trainer_revenue': memRev,
      });
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Phase 4 Web-Parity Operations (WorkTimes synced + Programs/Exercises/
  // Nutrition/Meals local-first)
  // ---------------------------------------------------------------------------

  Future<List<Map<String, Object?>>> listWorkTimes() => db.db.rawQuery('''
        SELECT w.*, u.name AS user_name
        FROM work_times w
        LEFT JOIN users u ON u.sync_uuid = w.user_uuid
        ORDER BY w.day_of_week ASC, w.start_time ASC
      ''');

  Future<void> saveWorkTime({
    String? uuid,
    required String userUuid,
    required String dayOfWeek,
    required String startTime,
    required String endTime,
    bool isActive = true,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final syncEnabled = mode == 'sync';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final branches = await db.db.query('branches', limit: 1);
    final branchUuid = branches.isNotEmpty ? branches.first['sync_uuid']?.toString() : null;
    final isNew = uuid == null || uuid.isEmpty;
    final targetUuid = isNew ? _uuid.v4() : uuid;
    var version = 1;
    var createdAt = nowIso;
    if (!isNew) {
      final ex = await db.db.query('work_times', where: 'sync_uuid = ?', whereArgs: [targetUuid], limit: 1);
      if (ex.isNotEmpty) {
        version = ((ex.first['sync_version'] as num?)?.toInt() ?? 1) + 1;
        createdAt = (ex.first['created_at'] ?? nowIso).toString();
      }
    }

    await db.atomic<void>((txn) async {
      final data = {
        'branch_uuid': branchUuid,
        'user_uuid': userUuid,
        'day_of_week': dayOfWeek,
        'start_time': startTime,
        'end_time': endTime,
        'is_active': isActive ? 1 : 0,
        'sync_version': version,
        'updated_at': nowIso,
      };
      if (isNew) {
        await txn.insert('work_times', {'sync_uuid': targetUuid, 'created_at': createdAt, ...data});
      } else {
        await txn.update('work_times', data, where: 'sync_uuid = ?', whereArgs: [targetUuid]);
      }
      if (!syncEnabled) return;
      await db.enqueueInTxn(txn,
          entityType: 'worktime',
          entityUuid: targetUuid,
          priority: 84,
          originNode: origin,
          branchUuid: branchUuid,
          payload: {
            'sync_uuid': targetUuid,
            'sync_version': version,
            'attributes': {
              'day_of_week': dayOfWeek,
              'start_time': startTime,
              'end_time': endTime,
              'is_active': isActive,
            },
            'foreign_uuids': {'branch_id': branchUuid, 'user_id': userUuid},
            'created_at': createdAt,
            'updated_at': nowIso,
          });
    }, notifyTables: {'work_times'});
  }

  Future<List<Map<String, Object?>>> listPrograms() => db.db.rawQuery('''
        SELECT p.*, u.name AS coach_name
        FROM programs p
        LEFT JOIN users u ON u.sync_uuid = p.coach_uuid
        ORDER BY p.created_at DESC
      ''');

  Future<void> saveProgram({
    String? uuid,
    required String name,
    String? description,
    String? coachUuid,
    bool isPublic = true,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final isNew = uuid == null || uuid.isEmpty;
    final targetUuid = isNew ? _uuid.v4() : uuid;
    await db.atomic<void>((txn) async {
      final data = {
        'coach_uuid': coachUuid?.isNotEmpty == true ? coachUuid : null,
        'name': name.trim(),
        'description': description?.trim().isNotEmpty == true ? description!.trim() : null,
        'is_public': isPublic ? 1 : 0,
        'updated_at': nowIso,
      };
      if (isNew) {
        await txn.insert('programs', {'sync_uuid': targetUuid, 'sync_version': 1, 'created_at': nowIso, ...data});
      } else {
        await txn.update('programs', data, where: 'sync_uuid = ?', whereArgs: [targetUuid]);
      }
    }, notifyTables: {'programs'});
  }

  Future<List<Map<String, Object?>>> listExercises() =>
      db.db.query('exercises', orderBy: 'is_active DESC, name ASC');

  Future<void> saveExercise({
    String? uuid,
    required String name,
    String? description,
    bool isActive = true,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final isNew = uuid == null || uuid.isEmpty;
    final targetUuid = isNew ? _uuid.v4() : uuid;
    await db.atomic<void>((txn) async {
      final data = {
        'name': name.trim(),
        'description': description?.trim().isNotEmpty == true ? description!.trim() : null,
        'is_active': isActive ? 1 : 0,
        'updated_at': nowIso,
      };
      if (isNew) {
        await txn.insert('exercises', {'sync_uuid': targetUuid, 'sync_version': 1, 'created_at': nowIso, ...data});
      } else {
        await txn.update('exercises', data, where: 'sync_uuid = ?', whereArgs: [targetUuid]);
      }
    }, notifyTables: {'exercises'});
  }

  Future<List<Map<String, Object?>>> listNutritionPrograms() => db.db.rawQuery('''
        SELECT n.*, u.name AS coach_name
        FROM nutrition_programs n
        LEFT JOIN users u ON u.sync_uuid = n.coach_uuid
        ORDER BY n.created_at DESC
      ''');

  Future<void> saveNutritionProgram({
    String? uuid,
    required String name,
    String? description,
    String? coachUuid,
    bool isPublic = true,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final isNew = uuid == null || uuid.isEmpty;
    final targetUuid = isNew ? _uuid.v4() : uuid;
    await db.atomic<void>((txn) async {
      final data = {
        'coach_uuid': coachUuid?.isNotEmpty == true ? coachUuid : null,
        'name': name.trim(),
        'description': description?.trim().isNotEmpty == true ? description!.trim() : null,
        'is_public': isPublic ? 1 : 0,
        'updated_at': nowIso,
      };
      if (isNew) {
        await txn.insert('nutrition_programs', {'sync_uuid': targetUuid, 'sync_version': 1, 'created_at': nowIso, ...data});
      } else {
        await txn.update('nutrition_programs', data, where: 'sync_uuid = ?', whereArgs: [targetUuid]);
      }
    }, notifyTables: {'nutrition_programs'});
  }

  Future<List<Map<String, Object?>>> listMeals() =>
      db.db.query('meals', orderBy: 'is_active DESC, name ASC');

  Future<void> saveMeal({
    String? uuid,
    required String name,
    String? description,
    String? category,
    bool isActive = true,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final isNew = uuid == null || uuid.isEmpty;
    final targetUuid = isNew ? _uuid.v4() : uuid;
    await db.atomic<void>((txn) async {
      final data = {
        'name': name.trim(),
        'description': description?.trim().isNotEmpty == true ? description!.trim() : null,
        'category': category?.trim().isNotEmpty == true ? category!.trim() : null,
        'is_active': isActive ? 1 : 0,
        'updated_at': nowIso,
      };
      if (isNew) {
        await txn.insert('meals', {'sync_uuid': targetUuid, 'sync_version': 1, 'created_at': nowIso, ...data});
      } else {
        await txn.update('meals', data, where: 'sync_uuid = ?', whereArgs: [targetUuid]);
      }
    }, notifyTables: {'meals'});
  }

  // ---------------------------------------------------------------------------
  // Staff Offline Authentication & Full Activity Audit Log
  // ---------------------------------------------------------------------------

  Future<bool> hasAnyStaffUsers() async {
    final rows = await db.db.query('users', columns: ['id'], limit: 1);
    return rows.isNotEmpty;
  }

  Future<String?> _effectiveDeviceBranchUuid() async {
    final stored = (await db.getState('device_branch_uuid'))?.trim() ?? '';
    if (stored.isNotEmpty) return stored;
    final scope = await db.getState('sync_scope');
    if (scope == 'branch') {
      final branches = await db.db.query('branches', columns: ['sync_uuid'], limit: 2);
      if (branches.length == 1) {
        return branches.first['sync_uuid']?.toString();
      }
    }
    return null;
  }

  Future<Map<String, Object?>?> restoreLoggedInUser() async {
    final uuid = await db.getState('logged_in_user_uuid');
    if (uuid == null || uuid.isEmpty) return null;
    final rows = await db.db.query(
      'users',
      where: 'sync_uuid = ? AND is_active = 1',
      whereArgs: [uuid],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final user = rows.first;
    final deviceBranchUuid = await _effectiveDeviceBranchUuid();
    if (deviceBranchUuid != null && deviceBranchUuid.isNotEmpty) {
      final userBranch = (user['branch_uuid'] ?? '').toString().trim();
      if (userBranch.isNotEmpty && userBranch != deviceBranchUuid) {
        await db.setState('logged_in_user_uuid', '');
        return null;
      }
    }
    return user;
  }

  Future<Map<String, Object?>> authenticateStaff({
    required String identifier,
    required String password,
  }) async {
    final id = identifier.trim().toLowerCase();
    if (id.isEmpty || password.isEmpty) {
      throw Exception('يرجى إدخال البريد الإلكتروني وكلمة المرور.');
    }
    final rows = await db.db.query(
      'users',
      where: '(LOWER(email) = ? OR phone = ?)',
      whereArgs: [id, identifier.trim()],
      orderBy: 'id DESC',
      limit: 20,
    );
    if (rows.isEmpty) {
      throw Exception('بيانات الدخول غير صحيحة.');
    }
    final deviceBranchUuid = await _effectiveDeviceBranchUuid();
    Map<String, Object?> user = rows.first;
    if (deviceBranchUuid != null && deviceBranchUuid.isNotEmpty) {
      user = rows.firstWhere(
        (r) {
          final ub = (r['branch_uuid'] ?? '').toString().trim();
          return (r['is_active'] as num?)?.toInt() != 0 && (ub == deviceBranchUuid || ub.isEmpty);
        },
        orElse: () => rows.first,
      );
    }
    if ((user['is_active'] as num?)?.toInt() == 0) {
      throw Exception('هذا الحساب موقوف حالياً.');
    }

    if (deviceBranchUuid != null && deviceBranchUuid.isNotEmpty) {
      final userBranchUuid = (user['branch_uuid'] ?? '').toString().trim();
      if (userBranchUuid.isNotEmpty && userBranchUuid != deviceBranchUuid) {
        await logActivity(
          userUuid: user['sync_uuid']?.toString(),
          userName: user['name']?.toString(),
          action: 'login_failed',
          entityType: 'user',
          entityUuid: user['sync_uuid']?.toString(),
          description: 'رفض دخول ${user['email'] ?? user['name']} — الحساب غير مضاف على هذا الفرع',
        );
        throw Exception('غير مصرح لهذا الحساب بالدخول على هذا الفرع.');
      }
    }

    final storedHash = (user['password'] ?? '').toString();
    if (storedHash.isEmpty) {
      throw Exception('لم يتم مزامنة كلمة المرور لهذا الحساب بعد. قم بالمزامنة أولاً.');
    }
    final normalizedHash = storedHash.startsWith(r'$2y$')
        ? '\$2a\$${storedHash.substring(4)}'
        : storedHash;
    final ok = BCrypt.checkpw(password, normalizedHash);
    if (!ok) {
      await logActivity(
        userUuid: user['sync_uuid']?.toString(),
        userName: user['name']?.toString(),
        action: 'login_failed',
        entityType: 'user',
        entityUuid: user['sync_uuid']?.toString(),
        description: 'محاولة تسجيل دخول فاشلة للحساب ${user['email'] ?? user['name']}',
      );
      throw Exception('كلمة المرور غير صحيحة.');
    }

    final userUuid = user['sync_uuid'].toString();
    await db.setState('logged_in_user_uuid', userUuid);
    await logActivity(
      userUuid: userUuid,
      userName: user['name']?.toString(),
      action: 'login',
      entityType: 'user',
      entityUuid: userUuid,
      description: 'تسجيل دخول الموظف ${user['name']}',
    );
    return user;
  }

  Future<Map<String, Object?>> createInitialAdminUser({
    required String name,
    required String email,
    required String password,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final uuid = _uuid.v4();
    final hash = BCrypt.hashpw(password, BCrypt.gensalt());
    final row = {
      'sync_uuid': uuid,
      'sync_version': 1,
      'name': name.trim(),
      'email': email.trim().toLowerCase(),
      'password': hash,
      'role_names': '["admin"]',
      'is_active': 1,
      'salary': 0.0,
      'created_at': nowIso,
      'updated_at': nowIso,
    };
    await db.db.insert('users', row);
    await db.setState('logged_in_user_uuid', uuid);
    await logActivity(
      userUuid: uuid,
      userName: name.trim(),
      action: 'login',
      entityType: 'user',
      entityUuid: uuid,
      description: 'إنشاء حساب المدير الأول وتسجيل الدخول: ${name.trim()}',
    );
    return row;
  }

  Future<void> logoutStaff() async {
    final current = await restoreLoggedInUser();
    if (current != null) {
      await logActivity(
        userUuid: current['sync_uuid']?.toString(),
        userName: current['name']?.toString(),
        action: 'logout',
        entityType: 'user',
        entityUuid: current['sync_uuid']?.toString(),
        description: 'تسجيل خروج الموظف ${current['name']}',
      );
    }
    await db.setState('logged_in_user_uuid', '');
  }

  Future<void> logActivity({
    String? userUuid,
    String? userName,
    required String action,
    String? entityType,
    String? entityUuid,
    required String description,
  }) async {
    final actor = (userUuid == null || userName == null) ? await restoreLoggedInUser() : null;
    await db.db.insert('activity_logs', {
      'sync_uuid': _uuid.v4(),
      'user_uuid': userUuid ?? actor?['sync_uuid']?.toString(),
      'user_name': userName ?? actor?['name']?.toString() ?? 'النظام',
      'action': action,
      'entity_type': entityType,
      'entity_uuid': entityUuid,
      'description': description,
      'created_at': DateTime.now().toIso8601String(),
    });
    db.notifyTablesChanged({'activity_logs'});
  }

  Future<List<Map<String, Object?>>> listActivityLogs({
    String query = '',
    String action = 'all',
    int limit = 30,
    int offset = 0,
  }) {
    final where = <String>[];
    final args = <Object?>[];
    if (action != 'all' && action.isNotEmpty) {
      where.add('action = ?');
      args.add(action);
    }
    final q = query.trim();
    if (q.isNotEmpty) {
      where.add('(description LIKE ? OR user_name LIKE ?)');
      args.addAll(['%$q%', '%$q%']);
    }
    final whereSql = where.isEmpty ? null : where.join(' AND ');
    return db.db.query(
      'activity_logs',
      where: whereSql,
      whereArgs: args,
      orderBy: 'created_at DESC',
      limit: limit,
      offset: offset,
    );
  }


  String _randomCode(int len) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random.secure();
    return List.generate(len, (_) => chars[rng.nextInt(chars.length)]).join();
  }
}
