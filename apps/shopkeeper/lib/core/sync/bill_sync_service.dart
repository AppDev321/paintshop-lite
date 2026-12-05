import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart' show compute;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_provider.dart';
import 'sync_status_provider.dart';
import 'sync_pull_protection.dart';
import '../database/app_database.dart';
import '../database/database_provider.dart';
import '../device/device_identity_provider.dart';
import '../../features/activation/data/activation_storage.dart';
import '../../features/activation/data/shop_setup_service.dart';
import '../../features/subscription/data/subscription_access_provider.dart';
import '../../features/subscription/data/subscription_access_controller.dart';
import '../../features/subscription/domain/shop_license.dart';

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
    onDataChanged: () {
      if (ref.mounted) ref.read(syncDataRevisionProvider.notifier).advance();
    },
    onActivityChanged: (running) {
      if (!ref.mounted) return;
      ref.read(syncActivityProvider.notifier).syncing(running);
      if (!running) ref.invalidate(syncStatusProvider);
    },
  ),
);

class BillSyncService {
  BillSyncService(
    this._db,
    this._supabase,
    this._setup,
    this._installationId,
    this._access, {
    this.onDataChanged,
    this.onActivityChanged,
  });
  final AppDatabase _db;
  final SupabaseClient _supabase;
  final ShopSetupService _setup;
  final Future<String> Function() _installationId;
  final SubscriptionAccessController _access;
  final void Function()? onDataChanged;
  final void Function(bool running)? onActivityChanged;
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
    final future = _sync(limit, manual: manual).whenComplete(() {
      _inFlight = null;
      onActivityChanged?.call(false);
    });
    _inFlight = future;
    onActivityChanged?.call(true);
    return future;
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
      throw StateError('Device session unavailable');
    }
    final installation = await _installationId();
    final existing = await _db
        .customSelect('SELECT id FROM shops LIMIT 1')
        .getSingleOrNull();
    if (existing != null && existing.read<String>('id') != d.shopId) {
      throw StateError('Shop mismatch');
    }
    var uploaded = 0;
    var after = 0;
    for (var i = 0; i < limit; i++) {
      final row = await _nextUpload(d.shopId, after, manual: manual);
      if (row == null) break;
      after = row.read<int>('queue_order');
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
        uploaded += await _db.customUpdate(
          "UPDATE sync_outbox SET status='synced',last_error=NULL,next_retry_at=NULL "
          "WHERE shop_id=? AND id=? AND status='processing' AND attempt_count=?",
          variables: [Variable(d.shopId), Variable(id), Variable(attempts)],
        );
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
        if (!applied || !hasMore) break;
      }
    } finally {
      if (dataChanged) onDataChanged?.call();
    }
    return uploaded;
  }

  Future<QueryRow?> _nextUpload(
    String shopId,
    int after, {
    required bool manual,
  }) => _db.customSelect(
    r'''WITH pending AS (
      SELECT o.rowid AS queue_order,o.id,o.status,o.next_retry_at,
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
    FROM pending p JOIN sync_outbox o ON o.rowid=p.queue_order
    WHERE p.queue_order>?2 AND p.status<>'conflict'
      AND (p.next_retry_at IS NULL OR julianday(p.next_retry_at) IS NULL
        OR julianday(p.next_retry_at)<=julianday(?3)
        OR (?4=1 AND p.status='failed'))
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
      Variable(after),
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
      'INSERT INTO sync_conflicts(id,shop_id,operation_id,local_payload,server_payload,reason,created_at) VALUES (?,?,?,?,?,?,?) ON CONFLICT(id) DO NOTHING',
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

  Future<int> _requireCurrentCloud(ActivationDetails d) async {
    final access = await _access.check(shopId: d.shopId, deviceId: d.deviceId);
    if (!access.canWrite ||
        access.license?.connectivityMode != ConnectivityMode.onlineOffline ||
        _supabase.auth.currentUser?.id != d.authUserId) {
      throw StateError('Device ya license verify nahi hui.');
    }
    final installation = await _installationId();
    final state = await _db.customSelect(
      'SELECT last_cursor FROM sync_state WHERE shop_id=?',
      variables: [Variable(d.shopId)],
    ).getSingle();
    final cursor = state.read<int>('last_cursor');
    final raw = await _supabase.rpc('lite_sync_pull', params: {
      'p_installation_id': installation,
      'p_cursor': cursor,
      'p_limit': 100,
    }).timeout(const Duration(seconds: 30));
    final response = Map<String, dynamic>.from(raw as Map);
    if (response['shop_id'] != d.shopId || response['cursor'] != cursor ||
        response['has_more'] != false ||
        response['changes'] is! List || (response['changes'] as List).isNotEmpty ||
        !(response['devices'] as List).any((device) =>
          device['id'] == d.deviceId && device['shop_id'] == d.shopId &&
          device['device_code'] == d.deviceCode && device['status'] == 'active')) {
      throw StateError('Cloud mein nayi tabdeeli hai. Pehle sync karein.');
    }
    return cursor;
  }

  static const _recordEditTables = {
    'edit_expense': 'expenses',
    'edit_customer': 'customers',
    'edit_painter': 'painters',
    'edit_worker': 'workers',
    'worker_status': 'workers',
  };

  Future<Map<String, dynamic>?> recordCloudPreview(String operationId) async {
    final d = await _setup.details();
    return _db.transaction(() => _recordCloudCandidate(d, operationId));
  }

  Future<Map<String, dynamic>?> _recordCloudCandidate(
    ActivationDetails d, String operationId,
  ) async {
    final operation = await _db.customSelect(
      "SELECT * FROM sync_outbox WHERE shop_id=? AND id=? AND status='conflict' AND last_error='VERSION_CONFLICT'",
      variables: [Variable(d.shopId), Variable(operationId)],
    ).getSingleOrNull();
    if (operation == null) return null;
    final table = _recordEditTables[operation.read<String>('operation_type')];
    if (table == null) return null;
    final entity = operation.read<String>('entity_id');
    final conflict = await _db.customSelect(
      "SELECT id FROM sync_conflicts WHERE shop_id=? AND operation_id=? AND status='pending' AND reason='VERSION_CONFLICT' AND local_payload=? LIMIT 2",
      variables: [Variable(d.shopId), Variable(operationId), Variable(operation.read<String>('payload'))],
    ).get();
    if (conflict.length != 1) return null;
    final localRow = await _db.customSelect(
      'SELECT * FROM $table WHERE shop_id=? AND id=?',
      variables: [Variable(d.shopId), Variable(entity)],
    ).getSingleOrNull();
    if (localRow == null) return null;
    final local = Map<String, dynamic>.from(localRow.data);
    final payload = _decodeSyncPayload(operation.read<String>('payload'));
    final proposedVersion = table == 'expenses'
        ? (payload['expected_version'] is int ? (payload['expected_version'] as int) + 1 : null)
        : payload['version'];
    if (local['version'] != proposedVersion) return null;
    final cursor = await _db.customSelect(
      'SELECT last_cursor FROM sync_state WHERE shop_id=?',
      variables: [Variable(d.shopId)],
    ).getSingleOrNull();
    if (cursor == null) return null;
    final protection = SyncPullProtection(_db, d.shopId);
    final others = await protection.pending(excludingOperationId: operationId);
    final held = await _db.customSelect(
      'SELECT first_sequence,last_sequence,changes FROM sync_deferred_groups WHERE shop_id=? ORDER BY first_sequence LIMIT 501',
      variables: [Variable(d.shopId)],
    ).get();
    if (held.length > 500) return null;
    final selected = <Map<String, dynamic>>[];
    final targetScope = PullScope();
    final unrelated = PullScope();
    Map<String, dynamic>? cloud;
    for (final entry in held) {
      final group = _decodeDeferredGroup(entry.read<String>('changes'));
      final scope = await protection.group(group);
      final matches = group.any((c) => c['entity_type'] == table && c['entity_id'] == entity);
      if (!matches) {
        unrelated.merge(scope);
        continue;
      }
      if (scope.unknown || group.length != 1) return null;
      final change = group.single;
      final raw = change['row'];
      if (change['action'] != 'upsert' || raw is! Map ||
          raw['id'] != entity || raw['shop_id'] != d.shopId ||
          raw['version'] is! int || (raw['version'] as int) < 1 ||
          change['sequence'] != entry.read<int>('first_sequence') ||
          change['sequence'] != entry.read<int>('last_sequence') ||
          (change['sequence'] as int) > cursor.read<int>('last_cursor')) return null;
      final next = Map<String, dynamic>.from(raw);
      if (cloud != null && (next['version'] as int) < (cloud['version'] as int)) return null;
      cloud = next;
      selected.add(Map<String, dynamic>.from(entry.data));
      targetScope.merge(scope);
    }
    final remote = cloud;
    if (remote == null || targetScope.overlaps(others) || targetScope.overlaps(unrelated)) return null;
    final fields = table == 'expenses'
        ? ['description','amount','payment_method','business_date','device_id','status']
        : ['name','phone','is_active'];
    if (fields.any((field) => !remote.containsKey(field))) return null;
    if (table == 'expenses') {
      for (final key in ['amount','payment_method','business_date','device_id','status']) {
        if (local[key] != remote[key]) return null;
      }
    } else {
      if (local['merged_into_id'] != null ||
          (table == 'workers' && (local['role'] != 'worker' || remote['role'] != 'worker'))) return null;
      if (remote['is_active'] is! bool) return null;
    }
    return {
      'operation_id': operationId,
      'table': table,
      'entity': entity,
      'cursor': cursor.read<int>('last_cursor'),
      'local': local,
      'cloud': remote,
      'groups': selected,
      'payload': operation.read<String>('payload'),
    };
  }

  Future<void> acceptCloudRecord(Map<String, dynamic> preview) async {
    if (_inFlight != null) throw StateError('Sync chal rahi hai.');
    final future = _acceptCloudRecord(preview).then((_) => 0).whenComplete(() {
      _inFlight = null;
      onActivityChanged?.call(false);
    });
    _inFlight = future;
    onActivityChanged?.call(true);
    await future;
  }

  Future<void> _acceptCloudRecord(Map<String, dynamic> preview) async {
    final d = await _setup.details();
    final cursor = await _requireCurrentCloud(d);
    await _db.transaction(() async {
      final id = preview['operation_id'] as String;
      final current = await _recordCloudCandidate(d, id);
      if (current == null || current['cursor'] != cursor ||
          jsonEncode(current) != jsonEncode(preview)) {
        throw StateError('Record badal gaya. Dobara check karein.');
      }
      final table = current['table'] as String;
      final entity = current['entity'] as String;
      final local = Map<String, dynamic>.from(current['local'] as Map);
      final remote = Map<String, dynamic>.from(current['cloud'] as Map);
      await _apply(table, Map<String, dynamic>.of(remote), d, replaceVersion: true);
      final saved = await _db.customSelect(
        'SELECT * FROM $table WHERE shop_id=? AND id=?',
        variables: [Variable(d.shopId), Variable(entity)],
      ).getSingle();
      if (saved.data['version'] != remote['version']) throw StateError('Cloud record not applied');
      final now = DateTime.now().toUtc().toIso8601String();
      await _db.customStatement(
        '''INSERT INTO audit_history(id,shop_id,device_id,entity_type,entity_id,
           action,before_data,after_data,reason,created_at,updated_at)
           VALUES (?,?,?,?,?,'resolve_cloud_record',?,?,?,?,?)''',
        [id,d.shopId,d.deviceId,table,entity,
          jsonEncode(local),jsonEncode({'cloud':remote,'rejected_payload':current['payload'],
            'held_groups':current['groups']}),
          'Shopkeeper accepted the cloud record.',now,now],
      );
      for (final group in current['groups'] as List) {
        await _db.customStatement(
          'DELETE FROM sync_deferred_groups WHERE shop_id=? AND first_sequence=?',
          [d.shopId,group['first_sequence']],
        );
      }
      await _db.customStatement(
        "UPDATE sync_conflicts SET status='resolved',resolved_at=? WHERE shop_id=? AND operation_id=? AND status='pending'",
        [now,d.shopId,id],
      );
      await _db.customStatement(
        "UPDATE sync_outbox SET status='synced',last_error='RESOLVED_CLOUD',next_retry_at=NULL WHERE shop_id=? AND id=? AND status='conflict'",
        [d.shopId,id],
      );
    });
    onDataChanged?.call();
  }

  Future<void> acceptCloudCashCorrection({
    required String operationId,
    required int localTotal,
    required int cloudTotal,
    required int cloudVersion,
  }) async {
    if (_inFlight != null) throw StateError('Sync chal rahi hai.');
    final d = await _setup.details();
    final cursor = await _requireCurrentCloud(d);
    await _db.transaction(() async {
      Never reject() => throw StateError(
        'Yeh record khud resolve nahi ho sakta. Admin se check karwayein.',
      );
      Map<String, dynamic> map(Object? value) =>
          value is Map ? Map<String, dynamic>.from(value) : reject();
      List<Map<String, dynamic>> maps(Object? value) =>
          value is List ? value.map(map).toList() : reject();
      bool sameIds(List<Map<String, dynamic>> a, List<Map<String, dynamic>> b) {
        final ids = a.map((row) => row['id']).toSet();
        return a.length == b.length && ids.length == a.length &&
            ids.containsAll(b.map((row) => row['id'])) &&
            b.map((row) => row['id']).toSet().length == b.length;
      }
      Future<List<Map<String, dynamic>>> rows(String sql, List<String> args) async =>
          (await _db.customSelect(sql,
            variables: args.map((value) => Variable(value)).toList(),
          ).get()).map((row) => Map<String, dynamic>.from(row.data)).toList();

      final current = await _db.customSelect(
        'SELECT last_cursor FROM sync_state WHERE shop_id=?',
        variables: [Variable(d.shopId)],
      ).getSingle();
      if (current.read<int>('last_cursor') != cursor) reject();
      final pending = await rows(
        "SELECT * FROM sync_outbox WHERE shop_id=? AND status<>'synced' LIMIT 2",
        [d.shopId],
      );
      if (pending.length != 1) reject();
      final op = pending.single;
      if (op['id'] != operationId || op['status'] != 'conflict' ||
          op['operation_type'] != 'correct_bill' ||
          op['last_error'] != 'VERSION_CONFLICT') reject();
      final billId = op['entity_id'] as String;
      final conflicts = await rows(
        "SELECT * FROM sync_conflicts WHERE shop_id=? AND operation_id=? AND status='pending'",
        [d.shopId, operationId],
      );
      if (conflicts.length != 1 ||
          conflicts.single['local_payload'] != op['payload'] ||
          conflicts.single['reason'] != 'VERSION_CONFLICT') reject();
      final payload = map(jsonDecode(op['payload'] as String));
      final patch = map(payload['changes']);
      final localItems = maps(payload['items']);
      final extra = map(payload['additional_payment']);
      if (payload['bill_id'] != billId || payload['correction_refund'] != null ||
          localItems.isEmpty || extra['bill_id'] != billId ||
          extra['shop_id'] != d.shopId || extra['device_id'] != d.deviceId ||
          extra['payment_method'] != 'cash' || extra['amount'] is! int ||
          (extra['amount'] as int) <= 0) reject();
      final localBill = (await rows(
        'SELECT * FROM bills WHERE shop_id=? AND id=?',
        [d.shopId,billId],
      )).single;
      if (localBill['customer_id'] != null || localBill['status'] != 'confirmed' ||
          localBill['total'] != localTotal || localBill['version'] != patch['version'] ||
          localBill['total'] != patch['total'] ||
          localBill['subtotal'] != patch['subtotal'] ||
          localBill['discount'] != patch['discount']) reject();
      for (final table in ['returns','refunds','painter_commissions','customer_payments']) {
        final link = table == 'customer_payments' ? 'source_bill_id' : 'bill_id';
        if ((await rows('SELECT id FROM $table WHERE shop_id=? AND $link=? LIMIT 1',
            [d.shopId,billId])).isNotEmpty) reject();
      }
      final items = await rows('SELECT * FROM bill_items WHERE shop_id=? AND bill_id=?',
        [d.shopId,billId]);
      if (!sameIds(items,localItems)) reject();
      for (final item in items) {
        final original = localItems.singleWhere((row) => row['id'] == item['id']);
        for (final key in ['bill_id','shop_id','product_variant_id','quantity_milli','sale_rate','total_amount','sort_order']) {
          if (item[key] != original[key]) reject();
        }
      }
      final payments = await rows('SELECT * FROM bill_payments WHERE shop_id=? AND bill_id=?',
        [d.shopId,billId]);
      if (payments.length != 2 ||
          payments.any((row) => row['status'] != 'confirmed' || row['payment_method'] != 'cash')) reject();
      final rejected = payments.singleWhere((row) => row['id'] == extra['id'], orElse: reject);
      if (rejected['amount'] != extra['amount'] || rejected['device_id'] != d.deviceId) reject();
      final original = payments.singleWhere((row) => row['id'] != extra['id']);
      if ((original['amount'] as int) + (rejected['amount'] as int) != localTotal) reject();

      final held = await rows('SELECT * FROM sync_deferred_groups WHERE shop_id=? LIMIT 2',
        [d.shopId]);
      if (held.length != 1) reject();
      final group = maps(jsonDecode(held.single['changes'] as String));
      final billChanges = group.where((c) => c['entity_type'] == 'bills').toList();
      final auditChanges = group.where((c) => c['entity_type'] == 'audit_history').toList();
      final paymentChanges = group.where((c) => c['entity_type'] == 'bill_payments').toList();
      final itemChanges = group.where((c) => c['entity_type'] == 'bill_items').toList();
      if (billChanges.length != 1 || auditChanges.length != 1 || paymentChanges.length != 1 ||
          itemChanges.isEmpty || group.length != 3 + itemChanges.length) reject();
      final cloud = map(billChanges.single['row']);
      final cloudAudit = map(auditChanges.single['row']);
      final cloudPayment = map(paymentChanges.single['row']);
      if ([billChanges.single,auditChanges.single,paymentChanges.single]
          .any((c) => c['action'] != 'upsert') ||
          [cloud,cloudAudit,cloudPayment].any((row) => row['shop_id'] != d.shopId) ||
          cloud['id'] != billId || cloud['customer_id'] != null ||
          cloud['status'] != 'confirmed' || cloud['total'] != cloudTotal ||
          cloud['version'] != cloudVersion || cloudVersion != patch['version'] ||
          cloud['bill_number'] != localBill['bill_number'] ||
          cloudAudit['entity_type'] != 'bill' || cloudAudit['entity_id'] != billId ||
          cloudAudit['action'] != 'correct_bill' ||
          cloudPayment['bill_id'] != billId || cloudPayment['status'] != 'confirmed' ||
          cloudPayment['payment_method'] != 'cash' || cloudPayment['id'] == extra['id'] ||
          cloudPayment['id'] == original['id'] || cloudPayment['amount'] is! int ||
          (original['amount'] as int) + (cloudPayment['amount'] as int) != cloudTotal) reject();

      final oldAudit = (await rows(
        "SELECT * FROM audit_history WHERE shop_id=? AND id=? AND entity_id=? AND action='correct_bill'",
        [d.shopId,payload['audit_id'] as String,billId],
      )).single;
      final beforeLocal = map(jsonDecode(oldAudit['before_data'] as String));
      final beforeCloud = map(cloudAudit['before_data']);
      final cloudBeforeItems = maps(beforeCloud['items']);
      if (beforeLocal['version'] != payload['expected_version'] ||
          beforeCloud['version'] != payload['expected_version'] ||
          beforeLocal['total'] != original['amount'] ||
          beforeCloud['total'] != original['amount'] ||
          !sameIds(maps(beforeLocal['items']),cloudBeforeItems)) reject();
      final deletedIds = itemChanges.where((c) => c['action'] == 'delete')
          .map((c) => c['entity_id']).toSet();
      if (deletedIds.length != cloudBeforeItems.length ||
          !deletedIds.containsAll(cloudBeforeItems.map((row) => row['id']))) reject();
      final newItems = itemChanges.where((c) => c['action'] == 'upsert')
          .map((c) => map(c['row'])).toList();
      if (newItems.isEmpty || itemChanges.length != deletedIds.length + newItems.length ||
          newItems.any((row) => row['bill_id'] != billId || row['shop_id'] != d.shopId) ||
          newItems.fold<int>(0,(sum,row) => sum + (row['line_total'] as int)) != cloud['subtotal'] ||
          (cloud['subtotal'] as int) - (cloud['discount'] as int) != cloudTotal) reject();

      await _db.customStatement('DELETE FROM bill_items WHERE shop_id=? AND bill_id=?',
        [d.shopId,billId]);
      await _db.customStatement(
        "DELETE FROM bill_payments WHERE shop_id=? AND bill_id=? AND id=? AND status='confirmed'",
        [d.shopId,billId,extra['id']],
      );
      if (!await _tryApplyGroup(group,d)) reject();
      final finalBill = (await rows('SELECT * FROM bills WHERE shop_id=? AND id=?',
        [d.shopId,billId])).single;
      final finalItems = await rows('SELECT * FROM bill_items WHERE shop_id=? AND bill_id=?',
        [d.shopId,billId]);
      final finalPayments = await rows('SELECT * FROM bill_payments WHERE shop_id=? AND bill_id=?',
        [d.shopId,billId]);
      if (finalBill['total'] != cloudTotal || finalBill['version'] != cloudVersion ||
          !sameIds(finalItems,newItems) ||
          finalItems.fold<int>(0,(sum,row) => sum + (row['total_amount'] as int)) != cloud['subtotal'] ||
          !sameIds(finalPayments,[original,cloudPayment]) ||
          finalPayments.any((row) => row['status'] != 'confirmed') ||
          finalPayments.fold<int>(0,(sum,row) => sum + (row['amount'] as int)) != cloudTotal) reject();
      final now = DateTime.now().toUtc().toIso8601String();
      await _db.customStatement(
        '''INSERT INTO audit_history(id,shop_id,device_id,entity_type,entity_id,
           action,before_data,after_data,reason,created_at,updated_at)
           VALUES (?,?,?,'bill',?,'resolve_cloud_cash_correction',?,?,?,?,?)''',
        [operationId,d.shopId,d.deviceId,billId,
          jsonEncode({'bill':localBill,'items':items,'payments':payments}),
          jsonEncode({'bill':finalBill,'items':finalItems,'payments':finalPayments,
            'rejected_operation':operationId,'held_group':group}),
          'Shopkeeper confirmed cloud goods and receipts; rejected local receipt was never received.',
          now,now],
      );
      await _db.customStatement(
        "UPDATE sync_conflicts SET status='resolved',resolved_at=? WHERE shop_id=? AND operation_id=? AND status='pending'",
        [now,d.shopId,operationId],
      );
      await _db.customStatement(
        "UPDATE sync_outbox SET status='synced',last_error='RESOLVED_CLOUD',next_retry_at=NULL WHERE shop_id=? AND id=? AND status='conflict'",
        [d.shopId,operationId],
      );
      await _db.customStatement(
        'DELETE FROM sync_deferred_groups WHERE shop_id=? AND first_sequence=?',
        [d.shopId,held.single['first_sequence']],
      );
    });
    onDataChanged?.call();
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
        .where((k) => k != key && k != 'shop_id')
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
