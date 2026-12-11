import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart' show compute;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_provider.dart';
import 'sync_status_provider.dart';
import 'sync_pull_protection.dart';
import 'offline_sync_recovery.dart';
import '../../features/backup/data/local_backup_service.dart';
import '../utils/money.dart';
import '../../features/khata/data/customer_due_query.dart';
import '../../features/reports/data/lite_reports_repository.dart';
import '../database/app_database.dart';
import '../database/database_provider.dart';
import '../device/device_identity_provider.dart';
import '../../features/activation/data/activation_storage.dart';
import '../../features/activation/data/shop_setup_service.dart';
import '../../features/subscription/data/subscription_access_provider.dart';
import '../../features/subscription/data/subscription_access_controller.dart';
import '../../features/subscription/domain/shop_license.dart';

part 'cloud_conflict_resolution.dart';

Map<String, dynamic> _decodeSyncPayload(String raw) =>
    jsonDecode(raw) as Map<String, dynamic>;

List<Map<String, dynamic>> _decodeDeferredGroup(String raw) =>
    (jsonDecode(raw) as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();

final syncDataRevisionProvider = NotifierProvider<SyncDataRevision, int>(
  SyncDataRevision.new,
);

class SyncDataRevision extends Notifier<int> {
  @override
  int build() => 0;

  void advance() => state++;
}

final billSyncServiceProvider = Provider<BillSyncService>(
  (ref) => BillSyncService(
    ref.watch(databaseProvider),
    ref.watch(supabaseProvider),
    ref.watch(shopSetupProvider),
    () => ref.read(installationIdProvider.future),
    ref.watch(subscriptionAccessProvider),
    hasRestoredBackup: ref.watch(localBackupProvider).hasRestoredBackup,
    onDataChanged: () {
      if (ref.mounted) ref.read(syncDataRevisionProvider.notifier).advance();
    },
    onFailureChanged: (failed) {
      if (ref.mounted) ref.read(syncFailureProvider.notifier).update(failed);
    },
    onActivityChanged: (running) {
      if (!ref.mounted) return;
      ref.read(syncActivityProvider.notifier).syncing(running);
      if (!running) ref.invalidate(syncStatusProvider);
    },
  ),
);

class SyncAccessFailure implements Exception {
  const SyncAccessFailure();

  static const message =
      'Shop ya device ki cloud access valid nahi hai. Admin se rabta karein. Local records mehfooz hain.';
}

class BillSyncService {
  BillSyncService(
    this._db,
    this._supabase,
    this._setup,
    this._installationId,
    this._access, {
    this.onDataChanged,
    this.onActivityChanged,
    this.onFailureChanged,
    this.hasRestoredBackup,
  });
  final AppDatabase _db;
  final SupabaseClient _supabase;
  final ShopSetupService _setup;
  final Future<String> Function() _installationId;
  final SubscriptionAccessController _access;
  final Future<bool> Function(ActivationDetails)? hasRestoredBackup;
  final void Function()? onDataChanged;
  final void Function(bool running)? onActivityChanged;
  final void Function(bool failed)? onFailureChanged;
  Future<int>? _inFlight;

  static const _sales = {
    'confirm_bill',
    'correct_bill',
    'cancel_bill',
    'create_return',
  };
  static const _columns = <String, Set<String>>{
    'shops': {
      'id',
      'name',
      'owner_name',
      'phone',
      'address',
      'status',
      'connectivity_mode',
      'max_devices',
      'created_at',
      'updated_at',
      'version',
    },
    'shop_devices': {
      'id',
      'shop_id',
      'auth_user_id',
      'device_name',
      'device_code',
      'installation_id',
      'platform',
      'status',
      'app_version',
      'activated_at',
      'last_seen_at',
      'revoked_at',
      'license_revision',
    },
    'shop_settings': {
      'shop_id',
      'bill_footer',
      'show_shop_address',
      'show_shop_phone',
      'auto_print_bill',
      'updated_at',
      'version',
    },
    'workers': {
      'id',
      'shop_id',
      'name',
      'phone',
      'role',
      'status',
      'created_at',
      'updated_at',
      'deactivated_at',
      'version',
    },
    'product_brands': {
      'id',
      'shop_id',
      'name',
      'is_active',
      'created_at',
      'updated_at',
      'version',
    },
    'product_categories': {
      'id',
      'shop_id',
      'name',
      'is_active',
      'created_at',
      'updated_at',
      'version',
    },
    'product_units': {
      'id',
      'shop_id',
      'name',
      'is_active',
      'created_at',
      'updated_at',
      'version',
    },
    'products': {
      'id',
      'shop_id',
      'name',
      'brand_id',
      'category_id',
      'is_active',
      'created_at',
      'updated_at',
      'version',
    },
    'product_variants': {
      'id',
      'shop_id',
      'product_id',
      'unit_id',
      'size',
      'color',
      'grade',
      'packing_value_milli',
      'packing_unit_id',
      'sale_rate',
      'is_active',
      'created_at',
      'updated_at',
      'version',
    },
    'customers': {
      'id',
      'shop_id',
      'name',
      'phone',
      'address',
      'notes',
      'is_active',
      'merged_into_id',
      'created_at',
      'updated_at',
      'version',
    },
    'painters': {
      'id',
      'shop_id',
      'name',
      'phone',
      'address',
      'notes',
      'is_active',
      'personal_customer_id',
      'merged_into_id',
      'created_at',
      'updated_at',
      'version',
    },
    'bills': {
      'id',
      'shop_id',
      'worker_id',
      'device_id',
      'business_date',
      'bill_number',
      'customer_id',
      'customer_name',
      'customer_phone',
      'status',
      'confirmed_at',
      'cancelled_at',
      'cancellation_reason',
      'notes',
      'subtotal',
      'discount',
      'total',
      'worker_name',
      'previous_due',
      'created_at',
      'updated_at',
      'version',
    },
    'bill_items': {
      'id',
      'shop_id',
      'bill_id',
      'product_variant_id',
      'product_name',
      'brand_name',
      'size',
      'color',
      'grade',
      'packing_description',
      'packing_value_milli',
      'packing_unit_name',
      'unit_name',
      'quantity_milli',
      'sale_rate',
      'total_amount',
      'sort_order',
      'created_at',
      'updated_at',
      'version',
    },
    'bill_payments': {
      'id',
      'shop_id',
      'created_at',
      'updated_at',
      'version',
      'bill_id',
      'amount',
      'payment_method',
      'notes',
      'device_id',
      'business_date',
      'status',
    },
    'customer_previous_dues': {
      'id',
      'shop_id',
      'created_at',
      'updated_at',
      'version',
      'customer_id',
      'amount',
      'notes',
      'device_id',
      'business_date',
      'status',
    },
    'customer_payments': {
      'id',
      'shop_id',
      'created_at',
      'updated_at',
      'version',
      'customer_id',
      'source_bill_id',
      'amount',
      'payment_method',
      'notes',
      'device_id',
      'business_date',
      'status',
    },
    'painter_commissions': {
      'id',
      'shop_id',
      'created_at',
      'updated_at',
      'version',
      'bill_id',
      'painter_id',
      'amount',
      'notes',
      'device_id',
      'business_date',
      'status',
    },
    'painter_payments': {
      'id',
      'shop_id',
      'created_at',
      'updated_at',
      'version',
      'painter_id',
      'amount',
      'payment_method',
      'notes',
      'device_id',
      'business_date',
      'status',
    },
    'expenses': {
      'id',
      'shop_id',
      'created_at',
      'updated_at',
      'version',
      'amount',
      'description',
      'payment_method',
      'device_id',
      'business_date',
      'status',
    },
    'returns': {
      'id',
      'shop_id',
      'created_at',
      'updated_at',
      'version',
      'bill_id',
      'total',
      'credit_offset',
      'notes',
      'device_id',
      'business_date',
      'status',
    },
    'return_items': {
      'id',
      'shop_id',
      'created_at',
      'updated_at',
      'version',
      'return_id',
      'bill_id',
      'bill_item_id',
      'quantity_milli',
      'amount',
    },
    'refunds': {
      'id',
      'shop_id',
      'created_at',
      'updated_at',
      'version',
      'bill_id',
      'return_id',
      'amount',
      'payment_method',
      'notes',
      'device_id',
      'business_date',
      'status',
    },
    'audit_history': {
      'id',
      'shop_id',
      'device_id',
      'admin_user_id',
      'entity_type',
      'entity_id',
      'action',
      'before_data',
      'after_data',
      'reason',
      'created_at',
      'updated_at',
      'version',
    },
  };

  Future<int> syncPendingBills({int limit = 20, bool manual = false}) async {
    final active = _inFlight;
    if (active != null) {
      final count = await active;
      if (!manual) return count;
    }
    final current = _inFlight;
    if (current != null) return current;
    final future = _runSync(limit, manual: manual).whenComplete(() {
      _inFlight = null;
      onActivityChanged?.call(false);
    });
    _inFlight = future;
    onActivityChanged?.call(true);
    return future;
  }

  Future<int> _runSync(int limit, {required bool manual}) async {
    try {
      return await _sync(limit, manual: manual);
    } catch (_) {
      onFailureChanged?.call(true);
      rethrow;
    }
  }

  Future<int> _sync(int limit, {required bool manual}) async {
    if (limit < 1 || limit > 50) throw ArgumentError.value(limit);
    final d = await _setup.details();
    final access = await _access.check(shopId: d.shopId, deviceId: d.deviceId);
    if (!access.canWrite ||
        access.license?.connectivityMode != ConnectivityMode.onlineOffline) {
      return 0;
    }
    if (_supabase.auth.currentUser?.id != d.authUserId) {
      throw const SyncAccessFailure();
    }
    final installation = await _installationId();
    final existing = await _db
        .customSelect('SELECT id FROM shops LIMIT 1')
        .getSingleOrNull();
    if (existing != null && existing.read<String>('id') != d.shopId) {
      throw StateError('Shop mismatch');
    }
    if (existing != null) {
      await _db.applyVerifiedShopMode(
        shopId: d.shopId,
        deviceId: d.deviceId,
        authUserId: d.authUserId,
        mode: 'online_offline',
      );
      final local = await _db.customSelect(
        'SELECT connectivity_mode FROM shops WHERE id=?',
        variables: [Variable(d.shopId)],
      ).getSingle();
      if (local.read<String>('connectivity_mode') != 'online_offline') {
        throw const SyncAccessFailure();
      }
    }
    try {
      final restored = await hasRestoredBackup?.call(d) ?? false;
      final ready = await OfflineSyncRecovery(_db, _supabase)
          .prepare(d, installation, restoredBackup: restored);
      if (!ready) return 0;
    } on AuthException {
      throw const SyncAccessFailure();
    } on PostgrestException catch (error) {
      if (error.code == '42501' || error.code == 'PGRST301') {
        throw const SyncAccessFailure();
      }
      rethrow;
    }
    var uploaded = 0;
    for (var i = 0; i < limit; i++) {
      final row = await _nextUpload(d.shopId, manual: manual);
      if (row == null) break;
      final id = row.read<String>('id');
      final raw = row.read<String>('payload');
      final type = row.read<String>('operation_type');
      final entity = row.read<String>('entity_id');
      final attempts = row.read<int>('attempt_count') + 1;
      final now = DateTime.now().toUtc();
      final claimed = await _db.customUpdate(
        "UPDATE sync_outbox SET status='processing',attempt_count=?,next_retry_at=? "
        "WHERE shop_id=? AND id=? AND status=? AND attempt_count=?",
        variables: [
          Variable(attempts),
          Variable(now.add(const Duration(minutes: 2)).toIso8601String()),
          Variable(d.shopId),
          Variable(id),
          Variable(row.read<String>('status')),
          Variable(attempts - 1),
        ],
      );
      if (claimed != 1) return uploaded;
      var stage = 'PAYLOAD';
      try {
        final payload = raw.length <= 2048
            ? _decodeSyncPayload(raw)
            : await compute(_decodeSyncPayload, raw);
        stage = 'REQUEST';
        final response = await _supabase
            .rpc(
              _sales.contains(type) ? 'lite_sync_sales_push' : 'lite_sync_push',
              params: {
                'p_installation_id': installation,
                'p_operation_id': id,
                'p_operation_type': type,
                'p_entity_id': entity,
                'p_payload': payload,
              },
            )
            .timeout(const Duration(seconds: 20));
        stage = 'RESPONSE';
        final result = Map<String, dynamic>.from(response as Map);
        if (result['status'] == 'conflict' ||
            result['status'] == 'unsupported') {
          final reason = (result['reason'] ?? 'SYNC_CONFLICT').toString();
          await _recordConflict(
            d.shopId,
            id,
            attempts,
            raw,
            reason,
            now,
            result,
          );
          continue;
        }
        if (result['status'] != 'synced' ||
            result['operation_id'] != id ||
            result['entity_id'] != entity) {
          throw StateError('Unexpected sync response');
        }
        final synced = await _db.transaction(() async {
          final changed = await _db.customUpdate(
          "UPDATE sync_outbox SET status='synced',last_error=NULL,next_retry_at=NULL "
          "WHERE shop_id=? AND id=? AND status='processing' AND attempt_count=?",
          variables: [Variable(d.shopId), Variable(id), Variable(attempts)],
        );
          if (changed == 1) {
            await _db.customStatement(
              "UPDATE sync_conflicts SET status='resolved',resolved_at=? WHERE shop_id=? AND operation_id=? AND status='pending'",
              [DateTime.now().toUtc().toIso8601String(), d.shopId, id],
            );
          }
          return changed;
        });
        uploaded += synced;
      } catch (error) {
        final String reason;
        if (error is PostgrestException) {
          final code = error.code ?? 'UNKNOWN';
          final safeCode =
              code.isNotEmpty &&
                  code.length <= 20 &&
                  !RegExp(r'[^A-Za-z0-9_]').hasMatch(code)
              ? code
              : 'UNKNOWN';
          reason = 'SERVER_$safeCode';
        } else if (error is TimeoutException) {
          reason = '${stage}_TIMEOUT';
        } else if (error is FormatException) {
          reason = '${stage}_FORMAT';
        } else if (error is ArgumentError) {
          reason = '${stage}_ARGUMENT';
        } else if (error is TypeError) {
          reason = '${stage}_TYPE';
        } else {
          reason = '${stage}_FAILED';
        }
        if (stage == 'PAYLOAD' &&
            (error is FormatException || error is TypeError)) {
          await _recordConflict(d.shopId, id, attempts, raw, reason, now);
          continue;
        }
        final delay = (1 << attempts.clamp(1, 4).toInt());
        await _db.customStatement(
          "UPDATE sync_outbox SET status='failed',next_retry_at=?,last_error=? "
          "WHERE shop_id=? AND id=? AND status='processing' AND attempt_count=?",
          [
            DateTime.now()
                .toUtc()
                .add(Duration(minutes: delay))
                .toIso8601String(),
            reason,
            d.shopId,
            id,
            attempts,
          ],
        );
        if (error is AuthException ||
            (error is PostgrestException &&
                (error.code == '42501' || error.code == 'PGRST301'))) {
          throw const SyncAccessFailure();
        }
        return uploaded;
      }
    }
    var dataChanged = false;
    try {
      for (var page = 0; page < 10; page++) {
        final state = await _db
            .customSelect(
              'SELECT last_cursor FROM sync_state WHERE shop_id=?',
              variables: [Variable(d.shopId)],
            )
            .getSingleOrNull();
        final cursor = state?.read<int>('last_cursor') ?? 0;
        final raw = await _supabase
            .rpc(
              'lite_sync_pull',
              params: {
                'p_installation_id': installation,
                'p_cursor': cursor,
                'p_limit': 100,
              },
            )
            .timeout(const Duration(seconds: 30));
        final response = Map<String, dynamic>.from(raw as Map);
        if (response['shop_id'] != d.shopId ||
            response['cursor'] is! int ||
            (response['cursor'] as int) < cursor) {
          throw StateError('Invalid sync page');
        }
        final next = response['cursor'] as int;
        final hasMore = response['has_more'] == true;
        if (hasMore && next == cursor) {
          throw StateError('Sync cursor did not advance');
        }
        final devices = (response['devices'] as List)
            .cast<Map<String, dynamic>>();
        if (!devices.any(
          (device) =>
              device['id'] == d.deviceId &&
              device['shop_id'] == d.shopId &&
              device['device_code'] == d.deviceCode &&
              device['status'] == 'active',
        )) {
          throw StateError('Active device missing from sync page');
        }
        final applied = await _db.transaction(() async {
          final current = await _db
              .customSelect(
                'SELECT last_cursor FROM sync_state WHERE shop_id=?',
                variables: [Variable(d.shopId)],
              )
              .getSingleOrNull();
          if ((current?.read<int>('last_cursor') ?? 0) != cursor) return false;
          await _apply(
            'shops',
            Map<String, dynamic>.from(response['shop'] as Map),
            d,
          );
          for (final rawDevice in devices) {
            final device = Map<String, dynamic>.from(rawDevice as Map);
            if (device['id'] == d.deviceId) {
              device['auth_user_id'] = d.authUserId;
              device['installation_id'] = installation;
            }
            await _apply('shop_devices', device, d);
          }
          final groups = _transactionGroups(response['changes'] as List, cursor, next);
          final appliedGroups = await _applyDownloadGroups(groups, d);
          if (appliedGroups) dataChanged = true;
          await _db.customStatement(
            'INSERT INTO sync_state(shop_id,last_cursor,last_synced_at) VALUES (?,?,?) ON CONFLICT(shop_id) DO UPDATE SET last_cursor=excluded.last_cursor,last_synced_at=excluded.last_synced_at',
            [
              d.shopId,
              next,
              hasMore ? null : DateTime.now().toUtc().toIso8601String(),
            ],
          );
          if (!hasMore) {
            final owner = await _db
                .customSelect(
                  "SELECT id FROM workers WHERE shop_id=? AND role='owner' AND status='active'",
                  variables: [Variable(d.shopId)],
                )
                .getSingleOrNull();
            if (owner == null) throw StateError('Shop owner missing');
            await _db.customStatement(
              'INSERT INTO shop_settings(shop_id,updated_at) VALUES (?,?) ON CONFLICT(shop_id) DO NOTHING',
              [d.shopId, DateTime.now().toUtc().toIso8601String()],
            );
            final seq = await _db
                .customSelect(
                  "SELECT coalesce(max(CAST(substr(bill_number,length(?)+2) AS INTEGER)),0)+1 AS next FROM bills WHERE shop_id=? AND device_id=? AND bill_number IS NOT NULL",
                  variables: [
                    Variable(d.deviceCode),
                    Variable(d.shopId),
                    Variable(d.deviceId),
                  ],
                )
                .getSingle();
            await _db.customStatement(
              'INSERT INTO local_device_state(device_id,next_bill_sequence,last_selected_worker_id) VALUES (?,?,?) ON CONFLICT(device_id) DO UPDATE SET next_bill_sequence=max(local_device_state.next_bill_sequence,excluded.next_bill_sequence)',
              [d.deviceId, seq.read<int>('next'), owner.read<String>('id')],
            );
          }
          return true;
        });
        dataChanged = dataChanged || (applied && next > cursor);
        if (applied && !hasMore) onFailureChanged?.call(false);
        if (!applied || !hasMore) break;
      }
    } on AuthException {
      throw const SyncAccessFailure();
    } on PostgrestException catch (error) {
      if (error.code == '42501' || error.code == 'PGRST301') {
        throw const SyncAccessFailure();
      }
      rethrow;
    } finally {
      if (dataChanged) onDataChanged?.call();
    }
    return uploaded;
  }

  Future<QueryRow?> _nextUpload(
    String shopId, {
    required bool manual,
  }) => _db.customSelect(
    r'''WITH pending AS (
      SELECT row_number() OVER (ORDER BY o.created_at,o.rowid) AS queue_order,o.id,o.status,o.next_retry_at,
        o.operation_type,o.entity_id,o.attempt_count,
        b.id AS bill_id,
        coalesce(b.customer_id,cp.customer_id,cd.customer_id,c.id) AS customer_id,
        coalesce(py.painter_id,pa.id) AS painter_id,
        pv.id AS product_variant_id,
        CASE WHEN json_valid(o.payload) THEN o.payload ELSE '{}' END AS safe_payload,
        w.id AS worker_entity_id,
        CASE WHEN o.operation_type='confirm_bill' THEN b.worker_id END AS bill_worker_id,
        CASE
          WHEN o.operation_type IN ('confirm_bill','correct_bill','cancel_bill','create_return')
            AND b.id IS NOT NULL THEN 1
          WHEN o.operation_type IN ('create_expense','edit_expense') AND e.id IS NOT NULL THEN 1
          WHEN o.operation_type='recover_customer' AND cp.id IS NOT NULL THEN 1
          WHEN o.operation_type='add_previous_due' AND cd.id IS NOT NULL THEN 1
          WHEN o.operation_type='pay_painter' AND py.id IS NOT NULL THEN 1
          WHEN o.operation_type IN ('create_worker','edit_worker','worker_status')
            AND w.id IS NOT NULL THEN 1
          WHEN o.operation_type IN ('create_customer','edit_customer') AND c.id IS NOT NULL THEN 1
          WHEN o.operation_type IN ('create_painter','edit_painter') AND pa.id IS NOT NULL THEN 1
          WHEN o.operation_type IN ('create_product','edit_product') AND pv.id IS NOT NULL
            AND json_valid(o.payload) THEN 1
          ELSE 0
        END AS known_scope
      FROM sync_outbox o
      LEFT JOIN returns r ON r.shop_id=o.shop_id AND r.id=o.entity_id
        AND o.operation_type='create_return'
      LEFT JOIN customer_payments cp ON cp.shop_id=o.shop_id AND cp.id=o.entity_id
        AND o.operation_type='recover_customer'
      LEFT JOIN bills b ON b.shop_id=o.shop_id AND b.id=CASE
        WHEN o.operation_type IN ('confirm_bill','correct_bill','cancel_bill') THEN o.entity_id
        WHEN o.operation_type='create_return' THEN r.bill_id
        ELSE cp.source_bill_id END
      LEFT JOIN customer_previous_dues cd ON cd.shop_id=o.shop_id
        AND cd.id=o.entity_id AND o.operation_type='add_previous_due'
      LEFT JOIN painter_payments py ON py.shop_id=o.shop_id
        AND py.id=o.entity_id AND o.operation_type='pay_painter'
      LEFT JOIN expenses e ON e.shop_id=o.shop_id
        AND e.id=o.entity_id AND o.operation_type IN ('create_expense','edit_expense')
      LEFT JOIN workers w ON w.shop_id=o.shop_id AND w.id=o.entity_id
        AND o.operation_type IN ('create_worker','edit_worker','worker_status')
      LEFT JOIN customers c ON c.shop_id=o.shop_id AND c.id=o.entity_id
        AND o.operation_type IN ('create_customer','edit_customer')
      LEFT JOIN painters pa ON pa.shop_id=o.shop_id AND pa.id=o.entity_id
        AND o.operation_type IN ('create_painter','edit_painter')
      LEFT JOIN product_variants pv ON pv.shop_id=o.shop_id AND pv.id=o.entity_id
        AND o.operation_type IN ('create_product','edit_product')
      WHERE o.shop_id=?1 AND o.status<>'synced'
    ), painter_scope AS (
      SELECT queue_order,painter_id FROM pending WHERE painter_id IS NOT NULL
      UNION
      SELECT p.queue_order,pc.painter_id FROM pending p
      JOIN painter_commissions pc ON pc.shop_id=?1 AND pc.bill_id=p.bill_id
    ), product_scope AS (
      SELECT queue_order,'variant' AS kind,product_variant_id AS key FROM pending
        WHERE product_variant_id IS NOT NULL
      UNION ALL
      SELECT p.queue_order,k.value,json_extract(p.safe_payload,'$.'||k.value)
        FROM pending p CROSS JOIN json_each('["product_id","brand_id","category_id","unit_id","packing_unit_id"]') k
        WHERE p.product_variant_id IS NOT NULL
      UNION ALL
      SELECT p.queue_order,'variant',json_extract(i.value,'$.product_variant_id')
        FROM pending p CROSS JOIN json_each(p.safe_payload,'$.items') i
        WHERE p.operation_type IN ('confirm_bill','correct_bill') AND i.type='object'
    )
    SELECT p.queue_order,p.id,p.status,p.next_retry_at,p.operation_type,p.entity_id,
      p.attempt_count,o.payload
    FROM pending p JOIN sync_outbox o ON o.id=p.id
    WHERE p.status<>'conflict'
      AND (p.next_retry_at IS NULL OR julianday(p.next_retry_at) IS NULL
        OR julianday(p.next_retry_at)<=julianday(?2)
        OR (?3=1 AND p.status='failed'))
      AND NOT EXISTS (
        SELECT 1 FROM pending earlier WHERE earlier.queue_order<p.queue_order
          AND (
            earlier.known_scope=0 OR p.known_scope=0
            OR earlier.entity_id=p.entity_id
            OR earlier.bill_id=p.bill_id
            OR earlier.customer_id=p.customer_id
            OR earlier.worker_entity_id=p.bill_worker_id
            OR earlier.bill_worker_id=p.worker_entity_id
            OR ((earlier.product_variant_id IS NOT NULL OR p.product_variant_id IS NOT NULL)
              AND EXISTS (
                SELECT 1 FROM product_scope a JOIN product_scope b
                  ON a.kind=b.kind AND a.key=b.key
                WHERE a.queue_order=earlier.queue_order AND b.queue_order=p.queue_order
              ))
            OR EXISTS (
              SELECT 1 FROM painter_scope a JOIN painter_scope b ON a.painter_id=b.painter_id
              WHERE a.queue_order=earlier.queue_order AND b.queue_order=p.queue_order
            )
          )
      )
    ORDER BY p.queue_order LIMIT 1''',
    variables: [
      Variable(shopId),
      Variable(DateTime.now().toUtc().toIso8601String()),
      Variable(manual ? 1 : 0),
    ],
  ).getSingleOrNull();

  Future<void> _recordConflict(
    String shopId,
    String id,
    int attempts,
    String payload,
    String reason,
    DateTime now, [
    Map<String, dynamic>? response,
  ]) => _db.transaction(() async {
    final updated = await _db.customUpdate(
      "UPDATE sync_outbox SET status='conflict',last_error=?,next_retry_at=NULL "
      "WHERE shop_id=? AND id=? AND status='processing' AND attempt_count=?",
      variables: [
        Variable(reason),
        Variable(shopId),
        Variable(id),
        Variable(attempts),
      ],
    );
    if (updated != 1) return;
    await _db.customStatement(
      'INSERT INTO sync_conflicts(id,shop_id,operation_id,local_payload,server_payload,reason,created_at) VALUES (?,?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET server_payload=excluded.server_payload,reason=excluded.reason,status=\'pending\',resolved_at=NULL',
      [
        id,
        shopId,
        id,
        payload,
        response == null ? null : jsonEncode(response),
        reason,
        now.toIso8601String(),
      ],
    );
  });

  List<List<Map<String, dynamic>>> _transactionGroups(
    List raw, int cursor, int next,
  ) {
    final result = <List<Map<String, dynamic>>>[];
    final seen = <String>{};
    String? active;
    var sequence = cursor;
    for (final entry in raw) {
      final change = Map<String, dynamic>.from(entry as Map);
      final number = change['sequence'];
      final group = change['transaction_group'];
      if (number is! int || number <= sequence || number > next ||
          group is! String || group.isEmpty) {
        throw StateError('Invalid cloud transaction group');
      }
      if (group != active) {
        if (!seen.add(group)) throw StateError('Split cloud transaction group');
        result.add([]);
        active = group;
      }
      result.last.add(change);
      sequence = number;
    }
    if (sequence != next) throw StateError('Incomplete cloud page');
    return result;
  }

  Future<bool> _applyDownloadGroups(
    List<List<Map<String, dynamic>>> groups, ActivationDetails d,
  ) async {
    final protection = SyncPullProtection(_db, d.shopId);
    final pending = await protection.pending();
    final blocked = PullScope();
    final saved = await _db.customSelect(
      'SELECT first_sequence,changes FROM sync_deferred_groups WHERE shop_id=? ORDER BY first_sequence LIMIT 501',
      variables: [Variable(d.shopId)],
    ).get();
    if (saved.length > 500) throw StateError('Deferred sync review required');
    var changed = false;
    for (final entry in saved) {
      final raw = entry.read<String>('changes');
      final group = raw.length <= 2048
          ? _decodeDeferredGroup(raw)
          : await compute(_decodeDeferredGroup, raw);
      final scope = await protection.group(group);
      if (scope.overlaps(pending) || scope.overlaps(blocked) ||
          !await _tryApplyGroup(group, d)) {
        blocked.merge(scope);
        continue;
      }
      await _db.customStatement(
        'DELETE FROM sync_deferred_groups WHERE shop_id=? AND first_sequence=?',
        [d.shopId, entry.read<int>('first_sequence')],
      );
      changed = true;
    }
    for (final group in groups) {
      final scope = await protection.group(group);
      if (scope.overlaps(pending) || scope.overlaps(blocked) ||
          !await _tryApplyGroup(group, d)) {
        await _db.customStatement(
          'INSERT INTO sync_deferred_groups(shop_id,first_sequence,last_sequence,changes) VALUES (?,?,?,?)',
          [d.shopId, group.first['sequence'], group.last['sequence'], jsonEncode(group)],
        );
        blocked.merge(scope);
      } else {
        changed = true;
      }
    }
    return changed;
  }

  Future<bool> _tryApplyGroup(
    List<Map<String, dynamic>> group, ActivationDetails d,
  ) async {
    try {
      await _db.transaction(() async {
        for (final change in group) {
          if (change['action'] == 'delete' && change['entity_type'] == 'bill_items') {
            final id = change['entity_id'];
            final version = change['version'];
            if (id is! String || id.length != 36 || version is! int ||
                version < 1 || change['row'] != null) {
              throw StateError('Invalid bill item deletion');
            }
            await _db.customStatement(
              'DELETE FROM bill_items WHERE shop_id=? AND id=? AND version<=?',
              [d.shopId, id, version],
            );
            continue;
          }
          if (change['action'] != 'upsert') {
            throw StateError('Unsupported cloud deletion; manual review required');
          }
          final table = change['entity_type'] as String;
          final row = Map<String, dynamic>.from(change['row'] as Map);
          final identity = table == 'shop_settings' ? row['shop_id'] : row['id'];
          if (identity != change['entity_id']) throw StateError('Invalid cloud identity');
          await _apply(table, row, d);
        }
      }, requireNew: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _apply(
    String table,
    Map<String, dynamic> row,
    ActivationDetails d, {
    bool replaceVersion = false,
  }) async {
    final allowed = _columns[table];
    if (allowed == null) throw StateError('Unknown sync entity');
    if ((table == 'shops' ? row['id'] : row['shop_id']) != d.shopId) {
      throw StateError('Cross-shop row rejected');
    }
    if (table == 'workers') {
      row['status'] = row['is_active'] == true ? 'active' : 'inactive';
      row['deactivated_at'] = row['is_active'] == true
          ? null
          : row['updated_at'];
    }
    if (table == 'bill_items') {
      row['product_variant_id'] = row['variant_id'];
      row['quantity_milli'] = ((row['quantity'] as num) * 1000).round();
      row['sale_rate'] = row['unit_rate'];
      row['total_amount'] = row['line_total'];
    }
    if (table == 'return_items') {
      row['quantity_milli'] = ((row['quantity'] as num) * 1000).round();
    }
    if (table == 'audit_history') {
      for (final key in ['before_data', 'after_data']) {
        if (row[key] != null && row[key] is! String) {
          row[key] = jsonEncode(row[key]);
        }
      }
    }
    final key = table == 'shop_settings' ? 'shop_id' : 'id';
    final values = <String, Object?>{};
    for (final entry in row.entries) {
      if (!allowed.contains(entry.key)) continue;
      final value = entry.value;
      values[entry.key] = value is bool ? (value ? 1 : 0) : value;
    }
    if (values[key] is! String) throw StateError('Missing row identity');
    final keys = values.keys.toList();
    final updates = keys
        .where((k) => k != key && k != 'shop_id' &&
            !(table == 'shops' && k == 'connectivity_mode'))
        .map((k) => '$k=excluded.$k')
        .join(',');
    final guard =
        table == 'shops' || table == 'shop_settings' || table == 'shop_devices'
        ? ''
        : replaceVersion
            ? " WHERE $table.shop_id=excluded.shop_id"
            : " WHERE $table.shop_id=excluded.shop_id AND $table.version<=excluded.version";
    await _db.customStatement(
      'INSERT INTO $table (${keys.join(',')}) VALUES (${List.filled(keys.length, '?').join(',')}) ON CONFLICT($key) DO UPDATE SET $updates$guard',
      values.values.toList(),
    );
  }
}
