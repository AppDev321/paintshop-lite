import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/activation/data/shop_setup_service.dart';
import '../database/app_database.dart';
import '../database/database_provider.dart';

final syncIssueRepositoryProvider = Provider<SyncIssueRepository>(
  (ref) => SyncIssueRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
  ),
);

class SyncIssueRepository {
  SyncIssueRepository(this._database, this._setup);

  final AppDatabase _database;
  final ShopSetupService _setup;

  Future<List<Map<String, Object?>>> list({required int offset}) async {
    final details = await _setup.details();
    final rows = await _database
        .customSelect(
          r'''SELECT o.id,o.operation_type,o.entity_id,o.status,o.last_error,
            o.attempt_count,o.created_at,b.bill_number,b.customer_name,
            b.total AS bill_total,b.discount AS bill_discount,
            b.version AS bill_version,
            CASE WHEN o.status='conflict' AND b.id IS NOT NULL THEN (
              SELECT json_extract(j.value,'$.row')
              FROM sync_deferred_groups dg CROSS JOIN json_each(dg.changes) j
              WHERE dg.shop_id=o.shop_id
                AND json_extract(j.value,'$.entity_type')='bills'
                AND json_extract(j.value,'$.action')='upsert'
                AND json_extract(j.value,'$.entity_id')=b.id
                AND json_extract(j.value,'$.row.shop_id')=o.shop_id
                AND json_extract(j.value,'$.row.id')=b.id
              ORDER BY json_extract(j.value,'$.sequence') DESC LIMIT 1
            ) END AS held_cloud_bill,
            CASE WHEN b.id IS NOT NULL THEN (
              SELECT coalesce(sum(bp.amount),0) FROM bill_payments bp
              WHERE bp.shop_id=o.shop_id AND bp.bill_id=b.id
                AND bp.status='confirmed'
            ) END AS bill_paid,
            e.description AS expense_description,
            coalesce(c.name,pc.name,dc.name,p.name,pp.name,w.name,pr.name)
              AS record_name,
            coalesce(e.amount,r.total,cp.amount,cd.amount,py.amount)
              AS record_amount
          FROM sync_outbox o
          LEFT JOIN returns r ON r.shop_id=o.shop_id AND r.id=o.entity_id
            AND o.operation_type='create_return'
          LEFT JOIN bills b ON b.shop_id=o.shop_id AND b.id=CASE
            WHEN o.operation_type IN ('confirm_bill','correct_bill','cancel_bill')
              THEN o.entity_id ELSE r.bill_id END
          LEFT JOIN expenses e ON e.shop_id=o.shop_id AND e.id=o.entity_id
            AND o.operation_type IN ('create_expense','edit_expense')
          LEFT JOIN customers c ON c.shop_id=o.shop_id AND c.id=o.entity_id
            AND o.operation_type IN ('create_customer','edit_customer')
          LEFT JOIN customer_payments cp ON cp.shop_id=o.shop_id
            AND cp.id=o.entity_id AND o.operation_type='recover_customer'
          LEFT JOIN customers pc ON pc.shop_id=o.shop_id AND pc.id=cp.customer_id
          LEFT JOIN customer_previous_dues cd ON cd.shop_id=o.shop_id
            AND cd.id=o.entity_id AND o.operation_type='add_previous_due'
          LEFT JOIN customers dc ON dc.shop_id=o.shop_id AND dc.id=cd.customer_id
          LEFT JOIN painters p ON p.shop_id=o.shop_id AND p.id=o.entity_id
            AND o.operation_type IN ('create_painter','edit_painter')
          LEFT JOIN painter_payments py ON py.shop_id=o.shop_id
            AND py.id=o.entity_id AND o.operation_type='pay_painter'
          LEFT JOIN painters pp ON pp.shop_id=o.shop_id AND pp.id=py.painter_id
          LEFT JOIN workers w ON w.shop_id=o.shop_id AND w.id=o.entity_id
            AND o.operation_type IN ('create_worker','edit_worker')
          LEFT JOIN product_variants pv ON pv.shop_id=o.shop_id
            AND pv.id=o.entity_id AND o.operation_type IN ('create_product','edit_product')
          LEFT JOIN products pr ON pr.shop_id=o.shop_id AND pr.id=pv.product_id
          WHERE o.shop_id=? AND o.status IN ('failed','conflict')
          ORDER BY o.rowid LIMIT 30 OFFSET ?''',
          variables: [Variable(details.shopId), Variable(offset)],
        )
        .get();
    return rows.map((row) {
      final result = Map<String, Object?>.of(row.data);
      final raw = result.remove('held_cloud_bill');
      if (raw is String) {
        try {
          final cloud = jsonDecode(raw);
          if (cloud is Map &&
              cloud['total'] is int &&
              cloud['discount'] is int &&
              cloud['version'] is int) {
            result['cloud_bill_total'] = cloud['total'];
            result['cloud_bill_discount'] = cloud['discount'];
            result['cloud_bill_version'] = cloud['version'];
            result['cloud_bill_status'] = cloud['status'];
            final localTotal = result['bill_total'];
            if (localTotal is int) {
              result['bill_difference'] = localTotal - (cloud['total'] as int);
            }
          }
        } on FormatException {
          return result;
        }
      }
      return result;
    }).toList();
  }

  Future<Map<String, int>?> cashAcceptancePreview(String operationId) async {
    final details = await _setup.details();
    final rows = await _database.customSelect(
      r'''WITH candidate AS (
  SELECT o.shop_id,o.entity_id AS bill_id,o.payload,b.total AS local_total,b.subtotal AS local_subtotal,b.discount AS local_discount,b.business_date
  FROM sync_outbox o JOIN bills b ON b.shop_id=o.shop_id AND b.id=o.entity_id
  WHERE o.shop_id=?1 AND o.id=?2 AND o.status='conflict'
    AND o.operation_type='correct_bill' AND o.last_error='VERSION_CONFLICT'
    AND b.customer_id IS NULL AND b.status='confirmed'
    AND (SELECT count(*) FROM sync_outbox x WHERE x.shop_id=o.shop_id AND x.status<>'synced')=1
    AND EXISTS(SELECT 1 FROM sync_conflicts x WHERE x.shop_id=o.shop_id AND x.operation_id=o.id AND x.status='pending' AND x.reason='VERSION_CONFLICT' AND x.local_payload=o.payload)
    AND (SELECT count(*) FROM sync_deferred_groups x WHERE x.shop_id=o.shop_id)=1
    AND json_valid(o.payload)
    AND json_type(o.payload,'$.additional_payment')='object'
    AND json_extract(o.payload,'$.correction_refund') IS NULL
    AND json_extract(o.payload,'$.bill_id')=b.id
    AND json_extract(o.payload,'$.changes.total')=b.total
    AND json_extract(o.payload,'$.changes.version')=b.version
    AND NOT EXISTS(SELECT 1 FROM returns r WHERE r.shop_id=b.shop_id AND r.bill_id=b.id)
    AND NOT EXISTS(SELECT 1 FROM refunds f WHERE f.shop_id=b.shop_id AND f.bill_id=b.id)
    AND NOT EXISTS(SELECT 1 FROM painter_commissions pc WHERE pc.shop_id=b.shop_id AND pc.bill_id=b.id)
    AND NOT EXISTS(SELECT 1 FROM customer_payments cp WHERE cp.shop_id=b.shop_id AND cp.source_bill_id=b.id)
), held AS (
  SELECT c.*,d.changes FROM candidate c JOIN sync_deferred_groups d ON d.shop_id=c.shop_id
  WHERE EXISTS(SELECT 1 FROM json_each(d.changes) j
    WHERE json_extract(j.value,'$.entity_type')='bills'
      AND json_extract(j.value,'$.entity_id')=c.bill_id)
), cloud AS (
  SELECT h.*,json_extract(b.value,'$.row.total') AS cloud_total,
    json_extract(b.value,'$.row.subtotal') AS cloud_subtotal,
    json_extract(b.value,'$.row.discount') AS cloud_discount,
    json_extract(p.value,'$.row.amount') AS cloud_extra,
    json_extract(p.value,'$.row.id') AS cloud_payment_id
  FROM held h CROSS JOIN json_each(h.changes) b CROSS JOIN json_each(h.changes) p
  WHERE json_extract(b.value,'$.entity_type')='bills'
    AND json_extract(b.value,'$.action')='upsert'
    AND json_extract(b.value,'$.entity_id')=h.bill_id
    AND json_extract(b.value,'$.row.id')=h.bill_id
    AND json_extract(b.value,'$.row.shop_id')=h.shop_id
    AND json_extract(b.value,'$.row.customer_id') IS NULL
    AND json_extract(b.value,'$.row.business_date')=h.business_date
    AND json_extract(b.value,'$.row.status')='confirmed'
    AND json_extract(b.value,'$.row.version')=json_extract(h.payload,'$.changes.version')
    AND json_extract(p.value,'$.entity_type')='bill_payments'
    AND json_extract(p.value,'$.action')='upsert'
    AND json_extract(p.value,'$.row.bill_id')=h.bill_id
    AND json_extract(p.value,'$.row.shop_id')=h.shop_id
    AND json_extract(p.value,'$.row.status')='confirmed'
    AND json_extract(p.value,'$.row.payment_method')='cash'
    AND (SELECT count(*) FROM json_each(h.changes) j WHERE json_extract(j.value,'$.entity_type')='bill_payments')=1
    AND (SELECT count(*) FROM json_each(h.changes) j WHERE json_extract(j.value,'$.entity_type')='bills')=1
    AND NOT EXISTS(SELECT 1 FROM json_each(h.changes) j WHERE json_extract(j.value,'$.entity_type') NOT IN ('bills','bill_items','bill_payments','audit_history'))
)
SELECT c.local_total,c.cloud_total,c.local_subtotal,c.cloud_subtotal,c.local_discount,c.cloud_discount,
  p.amount AS local_extra,c.cloud_extra,r.amount AS original_receipt,
  (SELECT coalesce(sum(b.total),0) FROM bills b WHERE b.shop_id=c.shop_id
    AND b.business_date=c.business_date AND b.status='confirmed')
  -(SELECT coalesce(sum(t.total),0) FROM returns t WHERE t.shop_id=c.shop_id
    AND t.business_date=c.business_date AND t.status='confirmed') AS date_net_sales
FROM cloud c JOIN bill_payments p ON p.shop_id=c.shop_id AND p.bill_id=c.bill_id
  AND p.id=json_extract(c.payload,'$.additional_payment.id')
JOIN bill_payments r ON r.shop_id=c.shop_id AND r.bill_id=c.bill_id AND r.id<>p.id
WHERE p.status='confirmed' AND r.status='confirmed'
  AND p.payment_method='cash' AND r.payment_method='cash'
  AND p.amount=json_extract(c.payload,'$.additional_payment.amount')
  AND p.amount>0 AND c.cloud_extra>0 AND r.amount>0
  AND c.cloud_payment_id NOT IN (p.id,r.id)
  AND c.local_total=r.amount+p.amount AND c.cloud_total=r.amount+c.cloud_extra
  AND (SELECT count(*) FROM bill_payments x WHERE x.shop_id=c.shop_id AND x.bill_id=c.bill_id)=2
LIMIT 2''',
      variables: [Variable(details.shopId), Variable(operationId)],
    ).get();
    if (rows.length != 1) return null;
    final row = rows.single;
    return {
      for (final key in [
        'local_total','cloud_total','local_subtotal','cloud_subtotal',
        'local_discount','cloud_discount','local_extra','cloud_extra',
        'original_receipt','date_net_sales',
      ]) key: row.read<int>(key),
    };
  }

  Future<void> makeRetryable(Object? id) async {
    final details = await _setup.details();
    await _database.customStatement(
      "UPDATE sync_outbox SET next_retry_at=NULL WHERE shop_id=? AND id=? AND status='failed'",
      [details.shopId, id],
    );
  }
}
