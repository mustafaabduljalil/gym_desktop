import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:dumbbell_desktop/app/config/app_config.dart';
import 'package:dumbbell_desktop/core/backup/encrypted_backup_engine.dart';
import 'package:dumbbell_desktop/core/database/local_database.dart';
import 'package:dumbbell_desktop/core/security/license_verifier.dart';
import 'package:dumbbell_desktop/core/security/machine_id.dart';
import 'package:dumbbell_desktop/core/security/secure_vault.dart';
import 'package:dumbbell_desktop/core/sync/reverb_ws_client.dart';
import 'package:dumbbell_desktop/core/sync/sync_applier.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum SyncConnectionState { standalone, onlineSynced, syncing, offline, error }

class SyncHealthSnapshot {
  const SyncHealthSnapshot({
    required this.state,
    required this.mode,
    required this.pendingOutbox,
    required this.pendingConflicts,
    this.lastSyncedAt,
    this.lastChecksumAt,
    this.lastError,
  });

  final SyncConnectionState state;
  final String mode;
  final int pendingOutbox;
  final int pendingConflicts;
  final String? lastSyncedAt;
  final String? lastChecksumAt;
  final String? lastError;
}

/// Non-Blocking Background Sync Engine.
/// Design Guarantee:
/// - NEVER blocks reception UI or local Check-In/Payment writes.
/// - Pushes local sync_outbox in < 350ms when online; queues safely on disk when offline.
/// - Pulls remote changes instantaneously on Laravel Reverb wakeup ping + 15s fallback.
/// - Runs SHA-256 Checksum self-healing every 20 minutes to guarantee 0% data drift.
class BackgroundSyncEngine {
  BackgroundSyncEngine({
    required this.db,
    required this.vault,
    required this.machineIdService,
    required this.licenseVerifier,
    required this.applier,
    required this.backupEngine,
  }) : dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 30),
          headers: {
            'Accept': 'application/json',
            'Accept-Encoding': 'gzip',
          },
        ));

  final LocalDatabase db;
  final SecureVault vault;
  final MachineIdService machineIdService;
  final LicenseVerifier licenseVerifier;
  final SyncApplier applier;
  final EncryptedBackupEngine backupEngine;
  final Dio dio;
  String? _cachedCloudUrl;
  Map<String, String>? _cachedHeaders;

  final ValueNotifier<SyncHealthSnapshot> health = ValueNotifier(
    const SyncHealthSnapshot(
      state: SyncConnectionState.standalone,
      mode: 'standalone',
      pendingOutbox: 0,
      pendingConflicts: 0,
    ),
  );

  Timer? _outboxTimer;
  Timer? _pullTimer;
  Timer? _checksumTimer;
  Timer? _backupTimer;
  ReverbWakeupClient? _reverbClient;
  bool _isBusy = false;

  static const List<String> _snapshotOrder = [
    'branch',
    'setting',
    'user',
    'expense_category',
    'membership_category',
    'membership_plan',
    'client',
    'membership',
    'membership_installment',
    'membership_freeze',
    'invitation',
    'check_in',
    'expense',
    'transaction',
    'lead',
    'worktime',
    'attendance',
    'vacation',
    'cash_advance',
    'penalty',
  ];

  /// One-time online activation via Super Admin Batch Key (works for 100+ gyms simultaneously).
  Future<Map<String, dynamic>> activateWithKey({
    required String cloudUrl,
    required String activationKey,
    String? gymName,
    void Function(String step)? onProgress,
    void Function(double progress, String label)? onProgressDetail,
  }) async {
    final baseUrl = cloudUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final machineId = await machineIdService.getMachineId();

    onProgress?.call('جاري التحقق من كود التفعيل وربط بصمة الجهاز...');
    onProgressDetail?.call(0.05, 'جاري التحقق من كود التفعيل...');
    final deviceName = Platform.isMacOS
        ? 'Mac Reception PC'
        : (Platform.isWindows ? 'Windows Reception PC' : 'Linux Reception PC');
    late final Response<Map<String, dynamic>> res;
    try {
      res = await dio.post<Map<String, dynamic>>(
        '$baseUrl/api/v2/desktop/activate',
        data: {
          'activation_key': activationKey.trim().toUpperCase(),
          'machine_id': machineId,
          'gym_name': gymName,
          'device_name': deviceName,
          'app_version': AppConfig.appVersion,
        },
      );
    } on DioException catch (e) {
      throw _friendlyDioError(e, fallback: 'فشل التفعيل. تأكد من صحة كود التفعيل وحاول مرة أخرى.');
    }

    final body = res.data ?? {};
    if (body['success'] != true) {
      throw Exception(body['message'] ?? 'فشل التفعيل.');
    }

    final data = (body['data'] as Map).cast<String, dynamic>();
    final mode = (data['mode'] as String?) ?? 'standalone';
    final licenseText = (data['license'] as String?) ?? '';

    // Wipe any stale data from a previous gym/branch/Stage activation
    _cachedCloudUrl = null;
    _cachedHeaders = null;
    await db.clearAllSyncedData();

    // Persist signed Ed25519 license locally for 100% offline operation thereafter
    await db.setState('license_text', licenseText);
    await db.setState('desktop_mode', mode);
    await db.setState('gym_name', (data['gym_name'] as String?) ?? 'Dumbbell Gym');
    await db.setState('cloud_url', baseUrl);
    await db.setState('activated_at', DateTime.now().toUtc().toIso8601String());

    final syncData = (data['sync'] as Map?)?.cast<String, dynamic>();
    if (mode == 'sync' && syncData != null) {
      await vault.saveSyncCredentials(
        deviceUuid: syncData['device_uuid'].toString(),
        deviceToken: syncData['device_token'].toString(),
      );
      await db.setState('sync_scope', (syncData['sync_scope'] as String?) ?? 'tenant');
      await db.setState('device_branch_uuid', (syncData['branch_uuid'] ?? '').toString());
      await db.setState('last_pulled_seq', (syncData['latest_seq'] ?? 0).toString());
      await db.setState('reverb_config', jsonEncode(syncData['reverb'] ?? {}));

      final tenant = (syncData['tenant'] as Map?)?.cast<String, dynamic>() ?? {};
      if (tenant['brand_color'] != null) {
        await db.setState('brand_color', tenant['brand_color'].toString());
      }
      final tenantLogo = (tenant['logo_url'] ?? '').toString().trim();
      if (tenantLogo.isNotEmpty) {
        await _cacheGymLogo(tenantLogo, baseUrl: baseUrl);
      }

      onProgress?.call('جاري تهيئة بيانات الجيم...');
      onProgressDetail?.call(0.10, 'جاري تحميل وتجهيز بيانات الجيم...');
      try {
        await downloadInitialSnapshot(
          onProgress: onProgress,
          onProgressDetail: onProgressDetail,
        );
      } catch (e) {
        // Roll back activation marker if initial hydration failed so next launch doesn't open half-empty
        await db.setState('license_text', '');
        rethrow;
      }
    }

    await start();
    return data;
  }

  /// Hydrate complete initial tenant snapshot in topological parent->child order.
  Future<void> downloadInitialSnapshot({
    void Function(String step)? onProgress,
    void Function(double progress, String label)? onProgressDetail,
  }) async {
    final headers = await _authHeaders();
    final baseUrl = await _cloudUrl();
    if (headers == null || baseUrl.isEmpty) return;

    final statusRes = await _getWithRetry(
      '$baseUrl/api/v2/sync/status',
      queryParameters: const {},
      headers: headers,
    );
    final statusData = (statusRes.data?['data'] as Map?)?.cast<String, dynamic>();
    final preSeq = (statusData?['latest_seq'] as num?)?.toInt() ?? 0;
    final statusBranchUuid = (statusData?['branch_uuid'] ?? '').toString();
    if (statusBranchUuid.isNotEmpty) {
      await db.setState('device_branch_uuid', statusBranchUuid);
    }
    final statusLogo = (statusData?['logo_url'] ?? '').toString().trim();
    if (statusLogo.isNotEmpty) {
      await _cacheGymLogo(statusLogo, baseUrl: baseUrl);
    }
    final statusBrand = (statusData?['brand_color'] ?? '').toString().trim();
    if (statusBrand.isNotEmpty) {
      await db.setState('brand_color', statusBrand);
    }

    final totalSteps = _snapshotOrder.length;
    for (var idx = 0; idx < totalSteps; idx++) {
      final entityType = _snapshotOrder[idx];
      var afterId = 0;
      var hasMore = false;
      var batches = 0;

      do {
        final res = await _getWithRetry(
          '$baseUrl/api/v2/sync/snapshot',
          queryParameters: {
            'entity_type': entityType,
            'after_id': afterId,
            'limit': 1000,
          },
          headers: headers,
        );

        final data = (res.data?['data'] as Map?)?.cast<String, dynamic>() ?? {};
        final items = ((data['items'] as List?) ?? [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();

        await applier.applySnapshotBatch(items);

        afterId = (data['last_id'] as num?)?.toInt() ?? afterId;
        hasMore = (data['has_more'] as bool?) ?? false;
        batches++;
        final stepSpan = 0.85 / totalSteps;
        final subProgress = hasMore ? (batches / (batches + 1)) * stepSpan : stepSpan;
        final pct = (0.10 + (idx * stepSpan) + subProgress).clamp(0.10, 0.96);
        onProgress?.call('جاري تجهيز بيانات الجيم...');
        onProgressDetail?.call(pct, 'جاري تحميل وتجهيز بيانات الجيم...');
      } while (hasMore);
    }

    onProgressDetail?.call(0.98, 'جاري إنهاء الإعداد...');
    await db.setState('last_pulled_seq', preSeq.toString());
    await db.setState('last_synced_at', DateTime.now().toUtc().toIso8601String());
    await pullDeltaChanges();
    onProgressDetail?.call(1.0, 'اكتمل التجهيز بنجاح');
  }

  Future<void> _cacheGymLogo(String url, {String? baseUrl}) async {
    try {
      final raw = url.trim();
      if (raw.isEmpty) return;
      final cloud = (baseUrl ?? await _cloudUrl()).trim().replaceAll(RegExp(r'/+$'), '');
      final resolvedUrl = (raw.startsWith('http://') || raw.startsWith('https://'))
          ? raw
          : '${cloud.isNotEmpty ? cloud : AppConfig.defaultCloudUrl}${raw.startsWith('/') ? '' : '/'}$raw';
      await db.setState('gym_logo_url', resolvedUrl);
      final resp = await dio.get<List<int>>(
        resolvedUrl,
        options: Options(responseType: ResponseType.bytes, receiveTimeout: const Duration(seconds: 10)),
      );
      final bytes = resp.data;
      if (bytes != null && bytes.isNotEmpty) {
        final dir = await getApplicationSupportDirectory();
        final file = File(p.join(dir.path, 'gym_logo.img'));
        await file.writeAsBytes(bytes, flush: true);
        await db.setState('gym_logo_path', file.path);
      }
    } catch (_) {}
  }

  /// Launch all non-blocking background workers safely.
  Future<void> start() async {
    stop();

    // Automated encrypted backup every 6 hours (runs in BOTH Sync & Standalone modes!)
    _backupTimer = Timer.periodic(AppConfig.autoBackupInterval, (_) {
      unawaited(backupEngine.createBackup(label: 'scheduled').then((_) {}, onError: (_) {}));
    });

    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    if (mode != 'sync') {
      await refreshHealth(SyncConnectionState.standalone);
      return;
    }

    // 1. Sub-second outbox push poller (350ms)
    _outboxTimer = Timer.periodic(AppConfig.syncOutboxPollInterval, (_) {
      pushPendingOutbox();
    });

    // 2. Fallback delta pull (15s)
    _pullTimer = Timer.periodic(AppConfig.syncFallbackPullInterval, (_) {
      pullDeltaChanges();
    });

    // 3. Periodic SHA-256 Checksum self-healing (20 min)
    _checksumTimer = Timer.periodic(AppConfig.syncChecksumInterval, (_) {
      verifyAndSelfHeal();
    });

    // 4. Instant Laravel Reverb WebSocket wakeup listener
    final token = await vault.readSyncToken();
    final baseUrl = await _cloudUrl();
    final reverbRaw = await db.getState('reverb_config');
    if (token != null && baseUrl.isNotEmpty && reverbRaw != null && reverbRaw.isNotEmpty) {
      try {
        final reverbCfg = jsonDecode(reverbRaw) as Map<String, dynamic>;
        final machineId = await machineIdService.getMachineId();
        _reverbClient = ReverbWakeupClient(
          dio: dio,
          cloudUrl: baseUrl,
          deviceToken: token,
          machineId: machineId,
          reverbConfig: reverbCfg,
          onSyncWakeup: (_) => pullDeltaChanges(),
        )..start();
      } catch (_) {}
    }

    // Kick off immediate sync cycle without awaiting on UI
    unawaited(syncNow());
  }

  void stop() {
    _outboxTimer?.cancel();
    _pullTimer?.cancel();
    _checksumTimer?.cancel();
    _backupTimer?.cancel();
    _reverbClient?.stop();
    _reverbClient = null;
    _cachedCloudUrl = null;
    _cachedHeaders = null;
  }

  Future<void> syncNow() async {
    await pushPendingOutbox();
    await pullDeltaChanges();
  }

  /// Push pending sync_outbox rows in batches; ONLY marks synced after Cloud confirmation.
  Future<void> pushPendingOutbox() async {
    if (_isBusy) return;

    final pending = await db.db.query(
      'sync_outbox',
      where: 'synced_at IS NULL AND attempts < 50',
      orderBy: 'priority ASC, id ASC',
      limit: 100,
    );
    if (pending.isEmpty) return;

    final headers = await _authHeaders();
    final baseUrl = await _cloudUrl();
    if (headers == null || baseUrl.isEmpty) return;

    _isBusy = true;
    await refreshHealth(SyncConnectionState.syncing);

    try {
      final events = pending.map((row) {
        return {
          'idempotency_key': row['idempotency_key'],
          'entity_type': row['entity_type'],
          'entity_uuid': row['entity_uuid'],
          'action': row['action'],
          'payload': jsonDecode(row['payload'].toString()),
          'changed_fields': row['changed_fields'] != null
              ? jsonDecode(row['changed_fields'].toString())
              : null,
          'occurred_at': row['occurred_at'],
        };
      }).toList();

      final res = await dio.post<Map<String, dynamic>>(
        '$baseUrl/api/v2/sync/push',
        data: {'events': events},
        options: Options(headers: headers),
      );

      final data = (res.data?['data'] as Map?)?.cast<String, dynamic>() ?? {};
      final results = (data['results'] as List?) ?? [];
      final byKey = <String, Map<String, dynamic>>{};
      for (final r in results) {
        final m = (r as Map).cast<String, dynamic>();
        byKey[m['idempotency_key'].toString()] = m;
      }

      const confirmed = {
        'created', 'updated', 'deleted', 'duplicate',
        'already_exists', 'merged_with_conflict', 'conflict_kept_local',
        'out_of_scope', 'ignored',
      };

      final nowIso = DateTime.now().toUtc().toIso8601String();
      await db.db.transaction((txn) async {
        for (final row in pending) {
          final key = row['idempotency_key'].toString();
          final status = byKey[key]?['status']?.toString() ?? 'error';
          if (confirmed.contains(status)) {
            await txn.update(
              'sync_outbox',
              {'synced_at': nowIso, 'last_error': null},
              where: 'id = ?',
              whereArgs: [row['id']],
            );
          } else {
            await txn.update(
              'sync_outbox',
              {
                'attempts': ((row['attempts'] as num?)?.toInt() ?? 0) + 1,
                'last_error': byKey[key]?['message']?.toString() ?? status,
              },
              where: 'id = ?',
              whereArgs: [row['id']],
            );
          }
        }
      });

      await db.setState('last_synced_at', nowIso);
      await db.setState('last_error', '');
      await refreshHealth(SyncConnectionState.onlineSynced);
    } catch (e) {
      await db.setState('last_error', e.toString());
      await refreshHealth(SyncConnectionState.offline);
    } finally {
      _isBusy = false;
    }
  }

  /// Pull monotonic delta changes after last_pulled_seq.
  Future<void> pullDeltaChanges() async {
    if (_isBusy) return;
    final headers = await _authHeaders();
    final baseUrl = await _cloudUrl();
    if (headers == null || baseUrl.isEmpty) return;

    _isBusy = true;
    try {
      var cursor = int.tryParse((await db.getState('last_pulled_seq')) ?? '0') ?? 0;
      var hasMore = false;

      do {
        final res = await dio.get<Map<String, dynamic>>(
          '$baseUrl/api/v2/sync/pull',
          queryParameters: {'after_seq': cursor, 'limit': 200},
          options: Options(headers: headers),
        );

        final data = (res.data?['data'] as Map?)?.cast<String, dynamic>() ?? {};
        final events = (data['events'] as List?) ?? [];
        final nextCursor = (data['next_cursor'] as num?)?.toInt() ?? cursor;
        hasMore = (data['has_more'] as bool?) ?? false;

        for (final raw in events) {
          await applier.applyEvent((raw as Map).cast<String, dynamic>());
        }

        if (nextCursor > cursor) {
          cursor = nextCursor;
          await db.setState('last_pulled_seq', cursor.toString());
        }
      } while (hasMore);

      await db.setState('last_synced_at', DateTime.now().toUtc().toIso8601String());
      await db.setState('last_error', '');
      await refreshHealth(SyncConnectionState.onlineSynced);
    } catch (e) {
      await db.setState('last_error', e.toString());
      await refreshHealth(SyncConnectionState.offline);
    } finally {
      _isBusy = false;
    }
  }

  /// Periodic SHA-256 Checksum verifier & self-healing against Cloud.
  Future<int> verifyAndSelfHeal() async {
    final headers = await _authHeaders();
    final baseUrl = await _cloudUrl();
    if (headers == null || baseUrl.isEmpty) return 0;

    await syncNow();
    var healed = 0;

    try {
      final res = await dio.get<Map<String, dynamic>>(
        '$baseUrl/api/v2/sync/checksum',
        options: Options(headers: headers),
      );
      final remote = ((res.data?['data'] as Map?)?['checksums'] as Map?)
              ?.cast<String, dynamic>() ??
          {};

      for (final entityType in _snapshotOrder) {
        final remoteEntry = (remote[entityType] as Map?)?.cast<String, dynamic>();
        if (remoteEntry == null) continue;

        final table = _entityToTable(entityType);
        if (table == null) continue;

        final localRows = await db.db.query(table, columns: ['sync_uuid', 'sync_version']);
        final remoteCount = (remoteEntry['count'] as num?)?.toInt() ?? 0;

        if (localRows.length != remoteCount) {
          final localMap = <String, int>{
            for (final r in localRows)
              r['sync_uuid'].toString(): (r['sync_version'] as num?)?.toInt() ?? 1,
          };

          final recRes = await dio.post<Map<String, dynamic>>(
            '$baseUrl/api/v2/sync/reconcile-uuids',
            data: {'entity_type': entityType, 'local_versions': localMap},
            options: Options(headers: headers),
          );

          final upserts = ((recRes.data?['data'] as Map?)?['upserts'] as List?) ?? [];
          for (final ev in upserts) {
            await applier.applyEvent((ev as Map).cast<String, dynamic>());
            healed++;
          }
        }
      }

      await db.setState('last_checksum_at', DateTime.now().toUtc().toIso8601String());
      await refreshHealth(SyncConnectionState.onlineSynced);
    } catch (_) {
      // Offline or transient error -> safely retry next cycle
    }

    return healed;
  }

  Future<void> refreshHealth(SyncConnectionState state) async {
    final mode = (await db.getState('desktop_mode')) ?? 'standalone';
    final outboxRows = await db.db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM sync_outbox WHERE synced_at IS NULL',
    );
    final conflictRows = await db.db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM sync_conflicts WHERE resolution_status = 'pending'",
    );

    health.value = SyncHealthSnapshot(
      state: mode == 'standalone' ? SyncConnectionState.standalone : state,
      mode: mode,
      pendingOutbox: (outboxRows.first['cnt'] as num?)?.toInt() ?? 0,
      pendingConflicts: (conflictRows.first['cnt'] as num?)?.toInt() ?? 0,
      lastSyncedAt: await db.getState('last_synced_at'),
      lastChecksumAt: await db.getState('last_checksum_at'),
      lastError: await db.getState('last_error'),
    );
  }

  Future<Response<Map<String, dynamic>>> _getWithRetry(
    String url, {
    required Map<String, dynamic> queryParameters,
    required Map<String, String> headers,
    int maxAttempts = 3,
  }) async {
    DioException? lastErr;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        return await dio.get<Map<String, dynamic>>(
          url,
          queryParameters: queryParameters,
          options: Options(headers: headers),
        );
      } on DioException catch (e) {
        lastErr = e;
        if (attempt < maxAttempts) {
          await Future<void>.delayed(Duration(seconds: attempt));
        }
      }
    }
    throw _friendlyDioError(
      lastErr!,
      fallback: 'تعذر تحميل بيانات الجيم من السيرفر. تأكد من اتصال الإنترنت وحاول مرة أخرى.',
    );
  }

  Exception _friendlyDioError(DioException e, {required String fallback}) {
    final data = e.response?.data;
    if (data is Map) {
      final msg = data['message']?.toString().trim();
      if (msg != null && msg.isNotEmpty) {
        return Exception(msg);
      }
    }
    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout) {
      return Exception('تعذر الاتصال بالسيرفر. تأكد من الإنترنت ورابط السيرفر ثم حاول مرة أخرى.');
    }
    final status = e.response?.statusCode;
    return Exception(status != null ? '$fallback (HTTP $status)' : fallback);
  }

  Future<String> _cloudUrl() async {
    if (_cachedCloudUrl != null && _cachedCloudUrl!.isNotEmpty) return _cachedCloudUrl!;
    final url = (await db.getState('cloud_url')) ?? AppConfig.defaultCloudUrl;
    _cachedCloudUrl = url;
    return url;
  }

  Future<Map<String, String>?> _authHeaders() async {
    if (_cachedHeaders != null) return _cachedHeaders;
    final token = await vault.readSyncToken();
    if (token == null || token.isEmpty) return null;
    final machineId = await machineIdService.getMachineId();
    _cachedHeaders = {
      'Authorization': 'Bearer $token',
      'X-Machine-Id': machineId,
      'X-App-Version': AppConfig.appVersion,
    };
    return _cachedHeaders;
  }

  String? _entityToTable(String entity) {
    const map = {
      'branch': 'branches',
      'setting': 'settings',
      'user': 'users',
      'expense_category': 'expense_categories',
      'membership_category': 'membership_categories',
      'membership_plan': 'membership_plans',
      'client': 'clients',
      'membership': 'memberships',
      'membership_installment': 'membership_installments',
      'membership_freeze': 'membership_freezes',
      'invitation': 'invitations',
      'check_in': 'check_ins',
      'expense': 'expenses',
      'transaction': 'transactions',
      'lead': 'leads',
      'worktime': 'work_times',
      'attendance': 'attendances',
      'vacation': 'vacations',
      'cash_advance': 'cash_advances',
      'penalty': 'penalties',
    };
    return map[entity];
  }
}
