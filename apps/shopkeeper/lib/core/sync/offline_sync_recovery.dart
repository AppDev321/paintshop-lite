import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/app_database.dart';
import '../database/operation_recorder.dart';
import '../../features/activation/data/activation_storage.dart';

String _encodeRecovery(Map<String, Object?> payload) => jsonEncode(payload);

class OfflineMigrationFailure implements Exception {
  const OfflineMigrationFailure(this.message);
  final String message;
}

class OfflineSyncRecovery {
  OfflineSyncRecovery(this._db, this._client);
  final AppDatabase _db;
  final SupabaseClient _client;

  static const _review =
      'Purane offline records ki mukammal migration ke liye admin se rabta karein. Local data mehfooz hai.';
  static const operationTypesSql = '''
    'create_customer','edit_customer','create_painter','edit_painter',
    'create_worker','edit_worker','worker_status','create_product','edit_product',
    'create_expense','edit_expense','add_previous_due','recover_customer','pay_painter',
    'confirm_bill','correct_bill','cancel_bill','create_return'
  ''';

  Future<bool> prepare(
    ActivationDetails d,
    String installation, {
    required bool restoredBackup,
  }) async {
    final args = [Variable(d.shopId), Variable(d.deviceId)];
    final historical = await _db.customSelect('''
      SELECT 1 AS present FROM shops s
      WHERE s.id=?1 AND (?3=1 OR s.connectivity_mode='offline_only'
        OR NOT EXISTS(SELECT 1 FROM sync_state z WHERE z.shop_id=s.id))
        AND (
          EXISTS(SELECT 1 FROM bills b WHERE b.shop_id=s.id
            AND b.device_id<>?2 AND b.status IN ('confirmed','cancelled'))
          OR EXISTS(SELECT 1 FROM audit_history a WHERE a.shop_id=s.id
            AND a.device_id IS NOT NULL AND a.device_id<>?2
            AND a.entity_type=a.action AND a.action IN ($operationTypesSql))
          OR EXISTS(SELECT 1 FROM returns r WHERE r.shop_id=s.id AND r.device_id<>?2)
        )
      LIMIT 1
    ''', variables: [...args, Variable(restoredBackup ? 1 : 0)]).getSingleOrNull();
    if (historical != null) throw const OfflineMigrationFailure(_review);
    final missing = await _db.customSelect('''
      SELECT b.id,b.version,b.status FROM bills b
      WHERE b.shop_id=?1 AND b.device_id=?2
        AND b.status IN ('confirmed','cancelled')
        AND NOT EXISTS(SELECT 1 FROM sync_outbox o WHERE o.shop_id=b.shop_id
          AND o.entity_id=b.id AND o.operation_type='confirm_bill')
        AND NOT EXISTS(SELECT 1 FROM audit_history a WHERE a.shop_id=b.shop_id
          AND a.device_id=b.device_id AND a.entity_id=b.id AND a.entity_type='confirm_bill'
          AND a.action='confirm_bill' AND a.after_data IS NOT NULL)
      ORDER BY b.confirmed_at,b.id LIMIT 21
    ''', variables: args).get();

    final unsupported = await _db.customSelect(r'''
      SELECT 1 AS present FROM returns r
      WHERE r.shop_id=?1 AND r.device_id=?2
        AND NOT EXISTS(SELECT 1 FROM sync_outbox o WHERE o.shop_id=r.shop_id
          AND o.entity_id=r.id AND o.operation_type='create_return')
        AND NOT EXISTS(SELECT 1 FROM audit_history a WHERE a.shop_id=r.shop_id
          AND a.device_id=r.device_id AND a.entity_id=r.id AND a.entity_type='create_return'
          AND a.action='create_return' AND a.after_data IS NOT NULL)
      UNION ALL
      SELECT 1 FROM audit_history a WHERE a.shop_id=?1 AND a.device_id=?2
        AND a.entity_type='bill' AND a.action IN ('correct_bill','cancel_bill')
        AND NOT EXISTS(SELECT 1 FROM sync_outbox o WHERE o.shop_id=a.shop_id
          AND o.entity_id=a.entity_id AND o.operation_type=a.action
          AND json_extract(CASE WHEN json_valid(o.payload) THEN o.payload ELSE '{}' END,'$.audit_id')=a.id)
        AND NOT EXISTS(SELECT 1 FROM audit_history j WHERE j.shop_id=a.shop_id
          AND j.device_id=a.device_id AND j.entity_id=a.entity_id
          AND j.entity_type=a.action AND j.action=a.action
          AND json_extract(CASE WHEN json_valid(j.after_data) THEN j.after_data ELSE '{}' END,'$.audit_id')=a.id)
      LIMIT 1
    ''', variables: args).getSingleOrNull();
    if (unsupported != null || missing.any((r) =>
        r.read<int>('version') != 1 || r.read<String>('status') != 'confirmed')) {
      throw const OfflineMigrationFailure(_review);
    }

    for (final candidate in missing.take(20)) {
      final id = candidate.read<String>('id');
      final remote = await _client.rpc('lite_sync_conflict_snapshot', params: {
        'p_installation_id': installation,
        'p_operation_type': 'confirm_bill',
        'p_entity_id': id,
      }).timeout(const Duration(seconds: 20));
      final snapshot = Map<String, dynamic>.from(remote as Map);
      final rows = snapshot['rows'];
      if (snapshot['shop_id'] != d.shopId || snapshot['device_id'] != d.deviceId ||
          snapshot['entity_id'] != id || rows is! Map || rows['bills'] is! List ||
          (rows['bills'] as List).isNotEmpty) {
        throw const OfflineMigrationFailure(_review);
      }
    }

    final missingPeople = await _db.customSelect('''
      WITH linked AS (
        SELECT 'customers' AS table_name,'create_customer' AS operation_type,
          c.id,c.name,c.phone,c.version,c.created_at,c.updated_at,c.is_active
        FROM sync_outbox o JOIN bills b ON b.shop_id=o.shop_id AND b.id=o.entity_id
        JOIN customers c ON c.shop_id=b.shop_id AND c.id=b.customer_id
        WHERE o.shop_id=?1 AND b.device_id=?2 AND o.operation_type='confirm_bill'
          AND o.status='conflict' AND o.last_error IN ('CUSTOMER_NOT_FOUND','DATA_CONFLICT')
          AND c.created_at<=b.confirmed_at AND c.merged_into_id IS NULL
        UNION
        SELECT 'painters','create_painter',p.id,p.name,p.phone,p.version,
          p.created_at,p.updated_at,p.is_active
        FROM sync_outbox o JOIN bills b ON b.shop_id=o.shop_id AND b.id=o.entity_id
        JOIN painter_commissions pc ON pc.shop_id=b.shop_id AND pc.bill_id=b.id
        JOIN painters p ON p.shop_id=pc.shop_id AND p.id=pc.painter_id
        WHERE o.shop_id=?1 AND b.device_id=?2 AND o.operation_type='confirm_bill'
          AND o.status='conflict' AND o.last_error IN ('CUSTOMER_NOT_FOUND','DATA_CONFLICT')
          AND p.created_at<=b.confirmed_at AND p.merged_into_id IS NULL
          AND p.personal_customer_id IS NULL
      )
      SELECT * FROM linked l WHERE l.version=1 AND l.is_active=1
        AND l.created_at=l.updated_at
        AND NOT EXISTS(SELECT 1 FROM sync_outbox o WHERE o.shop_id=?1
          AND o.entity_id=l.id AND o.operation_type=l.operation_type)
        AND NOT EXISTS(SELECT 1 FROM audit_history a WHERE a.shop_id=?1
          AND a.entity_id=l.id AND a.action=l.operation_type)
      ORDER BY l.created_at,l.id LIMIT 20
    ''', variables: args).get();
    final absentPeople = <QueryRow>[];
    for (final person in missingPeople) {
      final id = person.read<String>('id');
      final operation = person.read<String>('operation_type');
      final table = person.read<String>('table_name');
      final remote = await _client.rpc('lite_sync_conflict_snapshot', params: {
        'p_installation_id': installation,
        'p_operation_type': operation,
        'p_entity_id': id,
      }).timeout(const Duration(seconds: 20));
      final snapshot = Map<String, dynamic>.from(remote as Map);
      final rows = snapshot['rows'];
      if (snapshot['shop_id'] != d.shopId || snapshot['device_id'] != d.deviceId ||
          snapshot['entity_id'] != id || snapshot['target_table'] != table ||
          rows is! Map || rows[table] is! List) {
        throw const OfflineMigrationFailure(_review);
      }
      if ((rows[table] as List).isEmpty) absentPeople.add(person);
    }

    await _db.transaction(() async {
      for (final person in absentPeople) {
        final id = person.read<String>('id');
        final table = person.read<String>('table_name');
        final operation = person.read<String>('operation_type');
        final stamp = person.read<String>('created_at');
        final current = await _db.customSelect(
          'SELECT id,name,phone,created_at,updated_at,version FROM $table '
          'WHERE shop_id=? AND id=? AND version=1 AND is_active=1 '
          'AND created_at=? AND updated_at=?',
          variables: [Variable(d.shopId),Variable(id),Variable(stamp),Variable(stamp)],
        ).getSingleOrNull();
        if (current == null || current.data['name'] != person.data['name'] ||
            current.data['phone'] != person.data['phone']) {
          throw const OfflineMigrationFailure(_review);
        }
        final exists = await _db.customSelect('''
          SELECT 1 AS present FROM audit_history WHERE shop_id=? AND entity_id=? AND action=?
          UNION ALL SELECT 1 FROM sync_outbox WHERE shop_id=? AND entity_id=? AND operation_type=?
          LIMIT 1
        ''', variables: [Variable(d.shopId),Variable(id),Variable(operation),
          Variable(d.shopId),Variable(id),Variable(operation)]).getSingleOrNull();
        if (exists != null) continue;
        await OperationRecorder.recordOffline(_db,d.shopId,d.deviceId,id,operation,id,
          jsonEncode({...current.data,'shop_id':d.shopId}),stamp);
      }
      final inserted = await _db.customUpdate('''
        INSERT INTO sync_outbox(id,shop_id,operation_type,entity_id,payload,created_at)
        SELECT a.id,a.shop_id,a.action,a.entity_id,a.after_data,a.created_at
        FROM audit_history a
        WHERE a.shop_id=?1 AND a.device_id=?2 AND a.entity_type=a.action
          AND a.action IN ($operationTypesSql) AND a.after_data IS NOT NULL
          AND NOT EXISTS(SELECT 1 FROM sync_outbox o WHERE o.shop_id=a.shop_id
            AND (o.id=a.id OR (o.operation_type=a.action AND o.entity_id=a.entity_id
              AND o.created_at=a.created_at AND o.payload=a.after_data)))
        ORDER BY a.rowid
      ''', variables: args);
      var recovered = inserted;
      for (final candidate in missing.take(20)) {
        final id = candidate.read<String>('id');
        final bill = await _db.customSelect('''
          SELECT * FROM bills WHERE shop_id=? AND id=? AND device_id=?
            AND status='confirmed' AND version=1
        ''', variables: [Variable(d.shopId),Variable(id),Variable(d.deviceId)]).getSingleOrNull();
        if (bill == null) throw const OfflineMigrationFailure(_review);
        final existing = await _db.customSelect('''
          SELECT 1 AS present FROM sync_outbox WHERE shop_id=? AND entity_id=?
            AND operation_type='confirm_bill' LIMIT 1
        ''', variables: [Variable(d.shopId),Variable(id)]).getSingleOrNull();
        if (existing != null) continue;
        final stamp = bill.read<String>('confirmed_at');
        Future<List<Map<String,Object?>>> linked(String table, String field, String order) async {
          final records = await _db.customSelect(
            'SELECT * FROM $table WHERE shop_id=? AND $field=? ORDER BY $order',
            variables: [Variable(d.shopId),Variable(id)],
          ).get();
          if (records.any((r) => r.data['version'] != 1 ||
              r.data['created_at'] != stamp ||
              (r.data.containsKey('status') && r.data['status'] != 'confirmed'))) {
            throw const OfflineMigrationFailure(_review);
          }
          return records.map((r) => r.data).toList();
        }
        final payload = await compute(_encodeRecovery, <String,Object?>{
          'bill': bill.data,
          'items': await linked('bill_items','bill_id','sort_order,id'),
          'payments': await linked('bill_payments','bill_id','id'),
          'recoveries': await linked('customer_payments','source_bill_id','id'),
          'commissions': await linked('painter_commissions','bill_id','id'),
        });
        if (utf8.encode(payload).length > 250000) throw const OfflineMigrationFailure(_review);
        await _db.customStatement('''
          INSERT INTO sync_outbox(id,shop_id,operation_type,entity_id,payload,created_at)
          VALUES (?,?, 'confirm_bill',?,?,?)
        ''', [id,d.shopId,id,payload,stamp]);
        recovered++;
      }
      if (recovered > 0) {
        await _db.customStatement(r'''
          UPDATE sync_outbox AS o SET status='pending',next_retry_at=NULL,
            last_error='OFFLINE_DEPENDENCY_RETRY'
          WHERE o.shop_id=? AND o.operation_type='confirm_bill' AND o.status='conflict'
            AND o.last_error IN ('DATA_CONFLICT','WORKER_NOT_FOUND','CUSTOMER_NOT_FOUND')
            AND json_valid(o.payload)
            AND EXISTS(SELECT 1 FROM sync_outbox p
              WHERE p.shop_id=o.shop_id AND p.status='pending' AND p.created_at<=o.created_at
              AND p.operation_type IN ('create_product','create_customer','create_worker','create_painter')
              AND EXISTS(SELECT 1 FROM audit_history a WHERE a.id=p.id AND a.shop_id=p.shop_id
                AND a.device_id=? AND a.entity_type=a.action)
              AND (p.entity_id=json_extract(o.payload,'$.bill.worker_id')
                OR p.entity_id=json_extract(o.payload,'$.bill.customer_id')
                OR EXISTS(SELECT 1 FROM json_each(o.payload,'$.items') i
                  WHERE json_extract(i.value,'$.product_variant_id')=p.entity_id)
                OR EXISTS(SELECT 1 FROM json_each(o.payload,'$.commissions') i
                  WHERE json_extract(i.value,'$.painter_id')=p.entity_id)))
        ''', [d.shopId,d.deviceId]);
      }
    });
    return missing.length <= 20;
  }
}
