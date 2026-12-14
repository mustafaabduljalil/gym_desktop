import 'dart:convert';
import 'package:dumbbell_desktop/core/database/local_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Idempotent, domain-aware applicator for Cloud -> Desktop sync events.
/// Maps portable UUID payloads directly into local SQLCipher tables without integer ID collisions.
class SyncApplier {
  SyncApplier(this._db);

  final LocalDatabase _db;

  static const Map<String, String> _entityTables = {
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

  static const Set<String> _appendOnlyEntities = {
    'transaction',
    'check_in',
    'expense',
    'penalty',
  };

  static const Map<String, Map<String, String>> _fkColumnRename = {
    'user': {'branch_id': 'branch_uuid'},
    'membership_plan': {'membership_category_id': 'membership_category_uuid'},
    'client': {'branch_id': 'branch_uuid'},
    'membership': {
      'branch_id': 'branch_uuid',
      'client_id': 'client_uuid',
      'trainer_id': 'trainer_uuid',
      'membership_category_id': 'membership_category_uuid',
      'membership_plan_id': 'membership_plan_uuid',
      'transferred_from_membership_id': 'transferred_from_membership_uuid',
    },
    'membership_installment': {
      'branch_id': 'branch_uuid',
      'membership_id': 'membership_uuid',
    },
    'membership_freeze': {
      'branch_id': 'branch_uuid',
      'membership_id': 'membership_uuid',
    },
    'invitation': {
      'branch_id': 'branch_uuid',
      'membership_id': 'membership_uuid',
    },
    'check_in': {
      'branch_id': 'branch_uuid',
      'client_id': 'client_uuid',
      'membership_id': 'membership_uuid',
      'trainer_id': 'trainer_uuid',
    },
    'expense': {
      'branch_id': 'branch_uuid',
      'expense_category_id': 'expense_category_uuid',
    },
    'transaction': {
      'branch_id': 'branch_uuid',
      'client_id': 'client_uuid',
      'membership_id': 'membership_uuid',
      'installment_id': 'installment_uuid',
    },
    'lead': {'branch_id': 'branch_uuid'},
    'worktime': {
      'branch_id': 'branch_uuid',
      'user_id': 'user_uuid',
    },
    'attendance': {
      'branch_id': 'branch_uuid',
      'user_id': 'user_uuid',
    },
    'vacation': {
      'branch_id': 'branch_uuid',
      'user_id': 'user_uuid',
      'approved_by': 'approved_by_uuid',
      'rejected_by': 'rejected_by_uuid',
    },
    'cash_advance': {
      'branch_id': 'branch_uuid',
      'user_id': 'user_uuid',
      'approved_by': 'approved_by_uuid',
      'rejected_by': 'rejected_by_uuid',
    },
    'penalty': {
      'branch_id': 'branch_uuid',
      'user_id': 'user_uuid',
      'created_by_id': 'created_by_id_uuid',
    },
  };

  /// High-speed batch applier for initial snapshot chunks (1 SQLite transaction per 1,000 rows = ~50x faster).
  /// Skips per-row membership recalculation during snapshot because Cloud memberships already carry exact totals.
  Future<int> applySnapshotBatch(List<Map<String, dynamic>> items) async {
    if (items.isEmpty) return 0;
    final affectedTables = <String>{};

    await _db.db.transaction((txn) async {
      final colCache = <String, Set<String>>{};

      for (final item in items) {
        final entityType = (item['entity_type'] as String?) ?? '';
        final entityUuid = (item['entity_uuid'] as String?) ?? '';
        final table = _entityTables[entityType];
        if (table == null || entityUuid.isEmpty) continue;

        final payload = _asMap(item['payload']);
        final attrs = _asMap(payload['attributes']);
        final foreignUuids = _asMap(payload['foreign_uuids']);
        final morphUuid = payload['morph_uuid'] is Map
            ? (payload['morph_uuid'] as Map).cast<String, dynamic>()
            : null;

        colCache[table] ??= await _getTableColumns(txn, table);
        final tableCols = colCache[table]!;

        final row = <String, Object?>{
          'sync_uuid': entityUuid,
          'sync_version': (payload['sync_version'] as num?)?.toInt() ?? 1,
        };

        for (final entry in attrs.entries) {
          if (tableCols.contains(entry.key)) {
            row[entry.key] = _normalizeSqlValue(entry.value);
          }
        }

        final fkMap = _fkColumnRename[entityType] ?? const {};
        for (final fkEntry in foreignUuids.entries) {
          final localCol = fkMap[fkEntry.key];
          if (localCol != null && tableCols.contains(localCol)) {
            row[localCol] = fkEntry.value?.toString();
          }
        }

        if (entityType == 'transaction' && morphUuid != null) {
          row['transactionable_entity'] = morphUuid['entity']?.toString();
          row['transactionable_uuid'] = morphUuid['uuid']?.toString();
        }

        if (tableCols.contains('created_at') && payload['created_at'] != null) {
          row['created_at'] = payload['created_at'].toString();
        }
        if (tableCols.contains('updated_at')) {
          row['updated_at'] =
              (payload['updated_at'] ?? DateTime.now().toUtc().toIso8601String())
                  .toString();
        }

        const requiredParents = <String, List<String>>{
          'memberships': ['client_uuid'],
          'membership_installments': ['membership_uuid'],
          'membership_freezes': ['membership_uuid'],
          'invitations': ['membership_uuid'],
          'check_ins': ['client_uuid', 'membership_uuid'],
          'work_times': ['user_uuid'],
          'attendances': ['user_uuid'],
          'vacations': ['user_uuid'],
          'cash_advances': ['user_uuid'],
          'penalties': ['user_uuid'],
        };
        var missingParent = false;
        for (final reqCol in (requiredParents[table] ?? const <String>[])) {
          if ((row[reqCol]?.toString() ?? '').isEmpty) {
            missingParent = true;
            break;
          }
        }
        if (missingParent) continue;

        final conflictAlgo = _appendOnlyEntities.contains(entityType)
            ? ConflictAlgorithm.ignore
            : ConflictAlgorithm.replace;
        await txn.insert(table, row, conflictAlgorithm: conflictAlgo);
        affectedTables.add(table);
      }
    });

    if (affectedTables.isNotEmpty) {
      _db.notifyTablesChanged(affectedTables);
    }
    return items.length;
  }

  Future<String> applyEvent(Map<String, dynamic> event) async {
    final idempotencyKey = (event['idempotency_key'] as String?) ?? '';
    final entityType = (event['entity_type'] as String?) ?? '';
    final entityUuid = (event['entity_uuid'] as String?) ?? '';
    final action = (event['action'] as String?) ?? 'upsert';
    final originNode = (event['origin_node'] as String?) ?? 'cloud';
    final table = _entityTables[entityType];

    if (table == null || entityUuid.isEmpty) {
      return 'ignored';
    }

    final affectedTables = <String>{table};

    final status = await _db.db.transaction<String>((txn) async {
      // 1. Strict idempotency deduplication
      if (idempotencyKey.isNotEmpty) {
        final seen = await txn.query(
          'sync_applied_events',
          where: 'idempotency_key = ?',
          whereArgs: [idempotencyKey],
          limit: 1,
        );
        if (seen.isNotEmpty) return 'duplicate';
      }

      if (action == 'delete') {
        await txn.delete(table, where: 'sync_uuid = ?', whereArgs: [entityUuid]);
        await _markApplied(txn, idempotencyKey, originNode);
        return 'deleted';
      }

      final payload = _asMap(event['payload']);
      final attrs = _asMap(payload['attributes']);
      final foreignUuids = _asMap(payload['foreign_uuids']);
      final morphUuid = payload['morph_uuid'] is Map
          ? (payload['morph_uuid'] as Map).cast<String, dynamic>()
          : null;

      final existingRows = await txn.query(
        table,
        where: 'sync_uuid = ?',
        whereArgs: [entityUuid],
        limit: 1,
      );
      final existing = existingRows.isNotEmpty ? existingRows.first : null;

      // Append-only entities never overwrite an already recorded ledger/check-in row
      if (_appendOnlyEntities.contains(entityType) && existing != null) {
        await _markApplied(txn, idempotencyKey, originNode);
        return 'already_exists';
      }

      final tableCols = await _getTableColumns(txn, table);
      final row = <String, Object?>{
        'sync_uuid': entityUuid,
        'sync_version': (payload['sync_version'] as num?)?.toInt() ?? 1,
      };

      for (final entry in attrs.entries) {
        if (tableCols.contains(entry.key)) {
          row[entry.key] = _normalizeSqlValue(entry.value);
        }
      }

      // Translate foreign_uuids (e.g. client_id -> client_uuid)
      final fkMap = _fkColumnRename[entityType] ?? const {};
      for (final fkEntry in foreignUuids.entries) {
        final localCol = fkMap[fkEntry.key];
        if (localCol != null && tableCols.contains(localCol)) {
          row[localCol] = fkEntry.value?.toString();
        }
      }

      // Guard against orphan legacy rows whose required parent was deleted on Cloud
      const requiredParents = <String, List<String>>{
        'memberships': ['client_uuid'],
        'membership_installments': ['membership_uuid'],
        'membership_freezes': ['membership_uuid'],
        'invitations': ['membership_uuid'],
        'check_ins': ['client_uuid', 'membership_uuid'],
      };
      for (final reqCol in (requiredParents[table] ?? const <String>[])) {
        final val = row[reqCol]?.toString() ?? '';
        if (val.isEmpty) {
          await _markApplied(txn, idempotencyKey, originNode);
          return 'skipped_orphan';
        }
      }

      if (entityType == 'transaction' && morphUuid != null) {
        row['transactionable_entity'] = morphUuid['entity']?.toString();
        row['transactionable_uuid'] = morphUuid['uuid']?.toString();
      }

      if (tableCols.contains('created_at') && payload['created_at'] != null) {
        row['created_at'] = payload['created_at'].toString();
      }
      if (tableCols.contains('updated_at')) {
        row['updated_at'] =
            (payload['updated_at'] ?? DateTime.now().toUtc().toIso8601String())
                .toString();
      }

      // Detect duplicate installment payment conflict without losing data
      if (entityType == 'membership_installment' && existing != null) {
        if (existing['status'] == 'paid' &&
            row['status'] == 'paid' &&
            existing['paid_at'] != null &&
            row['paid_at'] != null &&
            existing['paid_at'] != row['paid_at']) {
          await txn.insert('sync_conflicts', {
            'entity_type': entityType,
            'entity_uuid': entityUuid,
            'conflict_type': 'duplicate_payment',
            'local_payload': jsonEncode(existing),
            'remote_payload': jsonEncode(payload),
            'resolution_status': 'pending',
            'notes': 'تم تحصيل نفس القسط محلياً وعلى السحابة — يرجى المراجعة.',
            'created_at': DateTime.now().toUtc().toIso8601String(),
          });
          affectedTables.add('sync_conflicts');
        }
      }

      if (existing != null) {
        final localVersion = (existing['sync_version'] as num?)?.toInt() ?? 1;
        final incomingVersion = (row['sync_version'] as num?)?.toInt() ?? 1;
        if (incomingVersion < localVersion && originNode != 'cloud-reconcile') {
          await _markApplied(txn, idempotencyKey, originNode);
          return 'stale_skipped';
        }
        final pendingOutbox = await txn.query(
          'sync_outbox',
          columns: ['id'],
          where: "entity_type = ? AND entity_uuid = ? AND status = 'pending'",
          whereArgs: [entityType, entityUuid],
          limit: 1,
        );
        if (pendingOutbox.isNotEmpty && incomingVersion <= localVersion && originNode != 'cloud-reconcile') {
          await _markApplied(txn, idempotencyKey, originNode);
          return 'deferred_local_pending';
        }
        row.remove('created_at');
        await txn.update(table, row, where: 'sync_uuid = ?', whereArgs: [entityUuid]);
      } else {
        final conflictAlgo = _appendOnlyEntities.contains(entityType)
            ? ConflictAlgorithm.ignore
            : ConflictAlgorithm.replace;
        await txn.insert(table, row, conflictAlgorithm: conflictAlgo);
      }

      // Domain reconciliation: recalculate membership paid/remaining or sessions_used
      if (entityType == 'transaction' && row['membership_uuid'] != null) {
        await _reconcileMembershipPaid(txn, row['membership_uuid'] as String);
        affectedTables.add('memberships');
      }
      if (entityType == 'check_in' && row['membership_uuid'] != null) {
        await _reconcileMembershipSessions(txn, row['membership_uuid'] as String);
        affectedTables.add('memberships');
      }

      await _markApplied(txn, idempotencyKey, originNode);
      return existing != null ? 'updated' : 'created';
    });

    _db.notifyTablesChanged(affectedTables);
    return status;
  }

  Future<void> _reconcileMembershipPaid(Transaction txn, String membershipUuid) async {
    final memRows = await txn.query(
      'memberships',
      where: 'sync_uuid = ?',
      whereArgs: [membershipUuid],
      limit: 1,
    );
    if (memRows.isEmpty) return;

    final mem = memRows.first;
    final sumRows = await txn.rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS total FROM transactions WHERE membership_uuid = ?',
      [membershipUuid],
    );
    final txSum = (sumRows.first['total'] as num?)?.toDouble() ?? 0.0;
    final credit = (mem['transferred_credit_amount'] as num?)?.toDouble() ?? 0.0;
    final totalPrice = (mem['total_price'] as num?)?.toDouble() ?? 0.0;
    final paid = credit + txSum;
    final remaining = (totalPrice - paid).clamp(0.0, double.infinity);

    await txn.update(
      'memberships',
      {
        'price_paid': paid,
        'remaining_amount': remaining,
        'is_installment': remaining > 0.01 ? 1 : 0,
      },
      where: 'sync_uuid = ?',
      whereArgs: [membershipUuid],
    );
  }

  Future<void> _reconcileMembershipSessions(Transaction txn, String membershipUuid) async {
    final countRows = await txn.rawQuery(
      'SELECT COUNT(*) AS cnt FROM check_ins WHERE membership_uuid = ?',
      [membershipUuid],
    );
    final cnt = (countRows.first['cnt'] as num?)?.toInt() ?? 0;
    await txn.update(
      'memberships',
      {'sessions_used': cnt},
      where: 'sync_uuid = ? AND total_sessions IS NOT NULL',
      whereArgs: [membershipUuid],
    );
  }

  Future<void> _markApplied(Transaction txn, String key, String originNode) async {
    if (key.isEmpty) return;
    await txn.insert(
      'sync_applied_events',
      {
        'idempotency_key': key,
        'origin_node': originNode,
        'applied_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<Set<String>> _getTableColumns(Transaction txn, String table) async {
    final rows = await txn.rawQuery('PRAGMA table_info($table)');
    return rows.map((r) => r['name'].toString()).toSet();
  }

  Object? _normalizeSqlValue(dynamic value) {
    if (value == null) return null;
    if (value is bool) return value ? 1 : 0;
    if (value is num || value is String) return value;
    return jsonEncode(value);
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) return value.cast<String, dynamic>();
    return <String, dynamic>{};
  }
}
