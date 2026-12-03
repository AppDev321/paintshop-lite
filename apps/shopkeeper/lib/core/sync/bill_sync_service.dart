import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_provider.dart';
import '../database/app_database.dart';
import '../database/database_provider.dart';
import '../device/device_identity_provider.dart';
import '../../features/activation/data/shop_setup_service.dart';

final billSyncServiceProvider = Provider<BillSyncService>((ref) {
  return BillSyncService(
    ref.watch(databaseProvider),
    ref.watch(supabaseProvider),
    ref.watch(shopSetupProvider),
    () => ref.read(installationIdProvider.future),
  );
});

class BillSyncService {
  BillSyncService(this._db, this._supabase, this._setup, this._installationId);

  final AppDatabase _db;
  final SupabaseClient _supabase;
  final ShopSetupService _setup;
  final Future<String> Function() _installationId;
  bool _running = false;

  /// Sends queued, fully-paid bills only. Unsupported bill features remain queued
  /// for a later handler; this method never deletes or silently skips an operation.
  Future<int> syncPendingBills({int limit = 10}) async {
    if (!const bool.fromEnvironment('ENABLE_CLOUD_BILL_SYNC', defaultValue: false)) {
      throw StateError('Cloud bill sync is disabled until validation is complete.');
    }
    if (limit < 1 || limit > 50) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 50');
    }

    if (_running) return 0;
    _running = true;
    try {
      final details = await _setup.details();
      final user = _supabase.auth.currentUser;
      if (user == null || user.id != details.authUserId) {
        throw StateError('Device sync authentication is unavailable.');
      }

      final now = DateTime.now().toUtc().toIso8601String();
      final rows = await _db
          .customSelect(
            '''SELECT o.id,o.entity_id,o.payload,o.attempt_count,a.worker_id
         FROM sync_outbox o
         JOIN audit_history a ON a.shop_id=o.shop_id
           AND a.entity_id=o.entity_id AND a.action='confirm_bill'
         WHERE o.shop_id=? AND o.operation_type='confirm_bill'
           AND ((o.status='pending' AND (o.next_retry_at IS NULL OR o.next_retry_at<=?))
           OR (o.status IN ('failed','processing') AND o.next_retry_at IS NOT NULL AND o.next_retry_at<=?))
         ORDER BY o.created_at,o.id LIMIT ?''',
            variables: [
              Variable<String>(details.shopId),
              Variable<String>(now),
              Variable<String>(now),
              Variable<int>(limit),
            ],
          )
          .get();

      if (rows.isEmpty) return 0;
      final installationId = await _installationId();
      var synced = 0;

      for (final row in rows) {
        final operationId = row.read<String>('id');
        final entityId = row.read<String>('entity_id');
        final workerId = row.read<String>('worker_id');
        final payload = jsonDecode(row.read<String>('payload'));
        if (payload is! Map<String, dynamic>) {
          await _markFailed(operationId, 'Invalid local bill payload');
          continue;
        }
        final unsupported =
            (payload['recoveries'] is List &&
                (payload['recoveries'] as List).isNotEmpty) ||
            (payload['commissions'] is List &&
                (payload['commissions'] as List).isNotEmpty) ||
            (payload['advance_applied'] as num? ?? 0) != 0 ||
            (payload['old_recovery'] as num? ?? 0) != 0 ||
            (payload['paid'] as num? ?? -1) != (payload['total'] as num? ?? -2);
        if (unsupported) continue;

        final retryAt = DateTime.now()
            .toUtc()
            .add(const Duration(minutes: 2))
            .toIso8601String();
        await _db.customStatement(
          "UPDATE sync_outbox SET status='processing',last_error=NULL,next_retry_at=? WHERE id=? AND status IN ('pending','failed','processing')",
          [retryAt, operationId],
        );

        try {
          await _supabase.rpc(
            'sync_confirm_bill',
            params: {
              'p_installation_id': installationId,
              'p_operation_id': operationId,
              'p_actor_id': workerId,
              'p_entity_id': entityId,
              'p_payload': payload,
            },
          );
          await _db.customStatement(
            "UPDATE sync_outbox SET status='synced',last_error=NULL,next_retry_at=NULL WHERE id=? AND status='processing'",
            [operationId],
          );
          await _db.customStatement(
            '''INSERT INTO sync_state (shop_id,last_cursor,last_synced_at)
             VALUES (?,0,?)
             ON CONFLICT(shop_id) DO UPDATE SET last_synced_at=excluded.last_synced_at''',
            [details.shopId, DateTime.now().toUtc().toIso8601String()],
          );
          synced++;
        } on PostgrestException catch (error) {
          final message = error.message;
          final isConflict =
              error.code == '40001' ||
              error.code == '23505' ||
              message.contains('CONFLICT') ||
              message.contains('MISMATCH');
          if (isConflict) {
            await _db.customStatement(
              "UPDATE sync_outbox SET status='conflict',last_error=? WHERE id=?",
              [message, operationId],
            );
          } else {
            await _markFailed(operationId, message);
          }
        } catch (error) {
          // Network and unexpected errors remain retryable; the operation ID makes
          // an already-committed server request safe to retry.
          await _markFailed(operationId, error.toString());
        }
      }
      return synced;
    } finally {
      _running = false;
    }
  }

  Future<void> _markFailed(String operationId, String reason) async {
    final row = await _db
        .customSelect(
          'SELECT attempt_count FROM sync_outbox WHERE id=?',
          variables: [Variable<String>(operationId)],
        )
        .getSingleOrNull();
    if (row == null) return;
    final attempts = row.read<int>('attempt_count') + 1;
    final exponent = attempts.clamp(1, 4).toInt();
    final delayMinutes = (1 << exponent).clamp(2, 30).toInt();
    final retryAt = DateTime.now()
        .toUtc()
        .add(Duration(minutes: delayMinutes))
        .toIso8601String();
    await _db.customStatement(
      "UPDATE sync_outbox SET status='failed',attempt_count=?,next_retry_at=?,last_error=? WHERE id=?",
      [
        attempts,
        retryAt,
        reason.length > 1000 ? reason.substring(0, 1000) : reason,
        operationId,
      ],
    );
  }
}
