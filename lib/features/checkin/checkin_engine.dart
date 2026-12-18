import 'package:dumbbell_desktop/core/database/local_database.dart';
import 'package:dumbbell_desktop/core/scanner/usb_scanner_service.dart';
import 'package:dumbbell_desktop/core/security/secure_vault.dart';
import 'package:dumbbell_desktop/core/services/sound_service.dart';
import 'package:uuid/uuid.dart';

enum CheckInVerdict { allowed, allowedWithDebt, limitExceeded, denied, notFound }

class CheckInOutcome {
  const CheckInOutcome({
    required this.verdict,
    required this.title,
    required this.subtitle,
    this.memberName,
    this.memberCode,
    this.remainingAmount = 0,
    this.daysRemaining = 0,
    this.sessionsRemaining,
  });

  final CheckInVerdict verdict;
  final String title;
  final String subtitle;
  final String? memberName;
  final String? memberCode;
  final double remainingAmount;
  final int daysRemaining;
  final int? sessionsRemaining;
}

/// 100% Offline Reception Check-In Engine.
/// Mirrors Dumbbell's Laravel `CheckInService` rules:
/// 1. Normalizes USB Barcode/QR input (including Arabic keyboard layout translation).
/// 2. Looks up membership by membership code -> client code/phone -> client name.
/// 3. Validates: Active client -> Not frozen -> No overdue debt past trial -> Not expired ->
///    Status ACTIVE -> Daily limit (<= 2/day) -> Remaining sessions.
/// 4. Writes CheckIn + increments sessions_used + appends to sync_outbox in ONE ACID transaction (~3ms).
class CheckInEngine {
  CheckInEngine({required this.db, required this.vault});

  final LocalDatabase db;
  final SecureVault vault;
  final _uuid = const Uuid();

  Future<CheckInOutcome> checkInByInput(String rawInput, {String method = 'qr_code'}) async {
    final outcome = await _evaluateAndRecord(rawInput, method: method);
    if (outcome.verdict == CheckInVerdict.allowed || outcome.verdict == CheckInVerdict.allowedWithDebt) {
      DesktopSoundService.instance.playNotification();
    } else {
      DesktopSoundService.instance.playAlarm();
    }
    return outcome;
  }

  Future<CheckInOutcome> _evaluateAndRecord(String rawInput, {String method = 'qr_code'}) async {
    final code = UsbScannerHelper.normalizeScanInput(rawInput);
    if (code.isEmpty) {
      return const CheckInOutcome(
        verdict: CheckInVerdict.notFound,
        title: 'يرجى إدخال كود أو مسح الباركود',
        subtitle: 'لم يتم استلام أي كود صالح.',
      );
    }

    // 1. Resolve membership by membership.code first, then client code/phone/name
    Map<String, Object?>? membership;
    Map<String, Object?>? client;

    final byMemCode = await db.db.query(
      'memberships',
      where: 'UPPER(code) = ?',
      whereArgs: [code.toUpperCase()],
      limit: 1,
    );

    if (byMemCode.isNotEmpty) {
      membership = byMemCode.first;
      final cRows = await db.db.query(
        'clients',
        where: 'sync_uuid = ?',
        whereArgs: [membership['client_uuid']],
        limit: 1,
      );
      if (cRows.isNotEmpty) client = cRows.first;
    } else {
      final cRows = await db.db.query(
        'clients',
        where: 'UPPER(code) = ? OR phone = ? OR full_name LIKE ?',
        whereArgs: [code.toUpperCase(), code, '%$code%'],
        limit: 1,
      );
      if (cRows.isNotEmpty) {
        client = cRows.first;
        // Prefer active membership, otherwise latest membership to explain denial clearly
        final mRows = await db.db.query(
          'memberships',
          where: 'client_uuid = ?',
          whereArgs: [client['sync_uuid']],
          orderBy: "CASE WHEN status = 'active' THEN 0 ELSE 1 END, adjusted_end_date DESC",
          limit: 1,
        );
        if (mRows.isNotEmpty) membership = mRows.first;
      }
    }

    if (client == null || membership == null) {
      return CheckInOutcome(
        verdict: CheckInVerdict.notFound,
        title: 'عضو أو اشتراك غير موجود',
        subtitle: 'لا توجد نتائج مطابقة للكود: $code',
      );
    }

    final memberName = client['full_name'].toString();
    final memberCode = client['code'].toString();
    final today = DateTime.now().toIso8601String().substring(0, 10);

    // 2. Client active check
    if (((client['is_active'] as num?)?.toInt() ?? 1) == 0) {
      return CheckInOutcome(
        verdict: CheckInVerdict.denied,
        title: 'حساب العضو موقوف',
        subtitle: '$memberName ($memberCode) — الحساب غير نشط.',
        memberName: memberName,
        memberCode: memberCode,
      );
    }

    // 3. Active approved freeze check
    final activeFreeze = await db.db.query(
      'membership_freezes',
      where: 'membership_uuid = ? AND is_approved = 1 AND from_date <= ? AND to_date >= ?',
      whereArgs: [membership['sync_uuid'], today, today],
      limit: 1,
    );
    if (activeFreeze.isNotEmpty) {
      return CheckInOutcome(
        verdict: CheckInVerdict.denied,
        title: 'الاشتراك مجمد حالياً',
        subtitle: '$memberName — مجمد حتى ${activeFreeze.first['to_date']}',
        memberName: memberName,
        memberCode: memberCode,
      );
    }

    // 4. Status & expiration check
    final status = membership['status'].toString();
    final endDate = (membership['adjusted_end_date'] ?? membership['end_date']).toString();
    final daysRemaining = DateTime.parse(endDate).difference(DateTime.parse(today)).inDays;

    if (status != 'active' || daysRemaining < 0) {
      return CheckInOutcome(
        verdict: CheckInVerdict.denied,
        title: 'الاشتراك منتهي أو غير نشط',
        subtitle: '$memberName — تاريخ الانتهاء: $endDate ($status)',
        memberName: memberName,
        memberCode: memberCode,
      );
    }

    // 5. Debt past trial_end_date check
    final remainingAmount = (membership['remaining_amount'] as num?)?.toDouble() ?? 0.0;
    final trialEnd = membership['trial_end_date']?.toString();
    if (remainingAmount > 0.01 && trialEnd != null && trialEnd.isNotEmpty && today.compareTo(trialEnd) > 0) {
      return CheckInOutcome(
        verdict: CheckInVerdict.denied,
        title: 'مرفوض — مديونية متأخرة (${remainingAmount.toStringAsFixed(0)} ج.م)',
        subtitle: '$memberName — انتهت فترة السماح في $trialEnd',
        memberName: memberName,
        memberCode: memberCode,
        remainingAmount: remainingAmount,
      );
    }

    // 6. Daily check-in limit (per branch, default 1/day)
    final targetBranchUuid = (membership['branch_uuid'] ?? '').toString().isNotEmpty
        ? membership['branch_uuid'].toString()
        : ((await db.getState('device_branch_uuid')) ?? '');
    var dailyLimit = 1;
    final bRows = targetBranchUuid.isNotEmpty
        ? await db.db.query(
            'branches',
            columns: ['daily_checkin_limit'],
            where: 'sync_uuid = ?',
            whereArgs: [targetBranchUuid],
            limit: 1,
          )
        : await db.db.query(
            'branches',
            columns: ['daily_checkin_limit'],
            orderBy: 'is_active DESC, id ASC',
            limit: 1,
          );
    if (bRows.isNotEmpty) {
      dailyLimit = ((bRows.first['daily_checkin_limit'] as num?)?.toInt() ?? 1).clamp(1, 100);
    }

    final todayCountRows = await db.db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM check_ins WHERE membership_uuid = ? AND substr(check_in_time, 1, 10) = ?',
      [membership['sync_uuid'], today],
    );
    final todayCount = (todayCountRows.first['cnt'] as num?)?.toInt() ?? 0;
    if (todayCount >= dailyLimit) {
      return CheckInOutcome(
        verdict: CheckInVerdict.limitExceeded,
        title: 'تجاوز الحد اليومي للدخول ($todayCount / $dailyLimit اليوم)',
        subtitle: '$memberName ($memberCode) — تنبيه أمني للاستقبال.',
        memberName: memberName,
        memberCode: memberCode,
      );
    }

    // 7. Limited sessions check
    final totalSessions = (membership['total_sessions'] as num?)?.toInt();
    final sessionsUsed = (membership['sessions_used'] as num?)?.toInt() ?? 0;
    if (totalSessions != null && totalSessions > 0 && sessionsUsed >= totalSessions) {
      return CheckInOutcome(
        verdict: CheckInVerdict.denied,
        title: 'نفد رصيد الحصص بالكامل',
        subtitle: '$memberName — استخدم $sessionsUsed من $totalSessions حصة.',
        memberName: memberName,
        memberCode: memberCode,
        sessionsRemaining: 0,
      );
    }

    // 8. Record Check-In + enqueue sync_outbox in ONE ACID transaction
    final checkInUuid = _uuid.v4();
    final nowIso = DateTime.now().toIso8601String();
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final origin = (await vault.readDeviceUuid()) ?? 'desktop-local';
    final mem = membership;
    final cli = client;

    await db.writeAndEnqueueOutbox<void>(
      entityType: 'check_in',
      entityUuid: checkInUuid,
      action: 'upsert',
      priority: 70,
      syncEnabled: mode == 'sync',
      originNode: origin,
      branchUuid: mem['branch_uuid']?.toString(),
      notifyTables: const {'check_ins', 'memberships'},
      writeOperation: (txn) async {
        await txn.insert('check_ins', {
          'sync_uuid': checkInUuid,
          'sync_version': 1,
          'branch_uuid': mem['branch_uuid'],
          'client_uuid': cli['sync_uuid'],
          'membership_uuid': mem['sync_uuid'],
          'trainer_uuid': mem['trainer_uuid'],
          'check_in_time': nowIso,
          'check_in_method': method,
          'created_at': nowIso,
          'updated_at': nowIso,
        });

        if (totalSessions != null && totalSessions > 0) {
          await txn.update(
            'memberships',
            {'sessions_used': sessionsUsed + 1, 'updated_at': nowIso},
            where: 'sync_uuid = ?',
            whereArgs: [mem['sync_uuid']],
          );
        }
      },
      buildPayload: (_, __) async => {
        'sync_uuid': checkInUuid,
        'sync_version': 1,
        'attributes': {
          'check_in_time': nowIso,
          'check_in_method': method,
        },
        'foreign_uuids': {
          'branch_id': mem['branch_uuid'],
          'client_id': cli['sync_uuid'],
          'membership_id': mem['sync_uuid'],
          'trainer_id': mem['trainer_uuid'],
        },
        'created_at': nowIso,
        'updated_at': nowIso,
      },
    );

    final remainingSessions =
        totalSessions != null && totalSessions > 0 ? (totalSessions - sessionsUsed - 1) : null;

    if (remainingAmount > 0.01) {
      return CheckInOutcome(
        verdict: CheckInVerdict.allowedWithDebt,
        title: 'مرحباً $memberName — يوجد قسط متبقي ${remainingAmount.toStringAsFixed(0)} ج.م',
        subtitle: 'متبقي $daysRemaining يوم${remainingSessions != null ? ' • $remainingSessions حصة' : ''}',
        memberName: memberName,
        memberCode: memberCode,
        remainingAmount: remainingAmount,
        daysRemaining: daysRemaining,
        sessionsRemaining: remainingSessions,
      );
    }

    return CheckInOutcome(
      verdict: CheckInVerdict.allowed,
      title: 'أهلاً بك، $memberName ($memberCode)',
      subtitle: 'اشتراك نشط • متبقي $daysRemaining يوم${remainingSessions != null ? ' • $remainingSessions حصة' : ''}',
      memberName: memberName,
      memberCode: memberCode,
      daysRemaining: daysRemaining,
      sessionsRemaining: remainingSessions,
    );
  }
}
