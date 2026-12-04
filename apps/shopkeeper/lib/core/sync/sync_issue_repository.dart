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

  Future<void> makeRetryable(Object? id) async {
    final details = await _setup.details();
    await _database.customStatement(
      "UPDATE sync_outbox SET next_retry_at=NULL WHERE shop_id=? AND id=? AND status='failed'",
      [details.shopId, id],
    );
  }
}
