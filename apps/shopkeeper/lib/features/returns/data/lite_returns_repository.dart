import 'dart:convert';
import 'package:flutter/foundation.dart' show compute;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/operation_recorder.dart';
import '../../../core/widgets/history_day_summary.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../khata/data/customer_due_query.dart';
import '../../subscription/data/license_write_guard.dart';
import '../../billing/models/lite_payment.dart';
import '../models/return_record.dart';

String _encodeReturnPayload(Map<String, Object?> payload) => jsonEncode(payload);

class LiteReturnsRepository {
  LiteReturnsRepository(this._db, this._setup, this._guard);

  final AppDatabase _db;
  final ShopSetupService _setup;
  final LicenseWriteGuard _guard;
  static const _uuid = Uuid();

  Future<List<ReturnableItem>> items(String billId) async {
    final d = await _setup.details();
    return _items(d.shopId, billId);
  }

  Future<List<ReturnableItem>> _items(String shop, String billId) async {
    final rows = await _db.customSelect(
      '''SELECT i.id,i.product_name,i.unit_name,i.sale_rate,i.quantity_milli,
                i.total_amount,b.subtotal,b.total,
                coalesce((SELECT sum(ri.quantity_milli) FROM return_items ri
                  JOIN returns r ON r.shop_id=ri.shop_id AND r.id=ri.return_id
                  WHERE ri.shop_id=i.shop_id AND ri.bill_item_id=i.id
                    AND r.status='confirmed'),0) AS returned_quantity,
                coalesce((SELECT sum(ri.amount) FROM return_items ri
                  JOIN returns r ON r.shop_id=ri.shop_id AND r.id=ri.return_id
                  WHERE ri.shop_id=i.shop_id AND ri.bill_item_id=i.id
                    AND r.status='confirmed'),0) AS returned_amount
         FROM bill_items i JOIN bills b ON b.shop_id=i.shop_id AND b.id=i.bill_id
         WHERE b.shop_id=? AND b.id=? AND b.status='confirmed'
         ORDER BY i.sort_order,i.id''',
      variables: [Variable(shop),Variable(billId)],
    ).get();
    var gross = 0;
    var allocated = 0;
    final items = <ReturnableItem>[];
    for (final row in rows) {
      final subtotal = row.read<int>('subtotal');
      final total = row.read<int>('total');
      gross += row.read<int>('total_amount');
      final cumulative = subtotal == 0 ? 0 :
          (BigInt.from(gross) * BigInt.from(total) ~/ BigInt.from(subtotal)).toInt();
      final net = cumulative - allocated;
      allocated = cumulative;
      final quantity = row.read<int>('quantity_milli') - row.read<int>('returned_quantity');
      final remaining = net - row.read<int>('returned_amount');
      if (quantity > 0 && remaining >= 0) {
        items.add(ReturnableItem(row.read<String>('id'), row.read<String>('product_name'),
          row.read<String>('unit_name'), quantity, row.read<int>('sale_rate'), remaining));
      }
    }
    return items;
  }

  Future<({List<ReturnableItem> items,int maximumCredit,int maximumRefund})> formData(String billId) async {
    final d=await _setup.details();
    return _db.transaction(() async {
      final row=await _db.customSelect(
        '''SELECT b.customer_id,b.total,
          coalesce((SELECT sum(p.amount) FROM bill_payments p WHERE p.shop_id=b.shop_id AND p.bill_id=b.id AND p.status='confirmed'),0) AS paid,
          coalesce((SELECT sum(r.credit_offset) FROM returns r WHERE r.shop_id=b.shop_id AND r.bill_id=b.id AND r.status='confirmed'),0) AS credited,
          coalesce((SELECT sum(f.amount) FROM refunds f WHERE f.shop_id=b.shop_id AND f.bill_id=b.id AND f.status='confirmed'),0) AS refunded,
          coalesce((SELECT sum(f.amount) FROM refunds f WHERE f.shop_id=b.shop_id AND f.bill_id=b.id AND f.return_id IS NULL AND f.status='confirmed'),0) AS correction_refunds
          FROM bills b WHERE b.shop_id=? AND b.id=? AND b.status='confirmed' ''',
        variables:[Variable(d.shopId),Variable(billId)],
      ).getSingleOrNull();
      if(row==null)throw StateError('Bill nahi mila.');
      final customer=row.readNullable<String>('customer_id');
      final due=row.read<int>('total')-row.read<int>('paid')+row.read<int>('correction_refunds')-row.read<int>('credited');
      var credit=0;
      if(customer!=null && due>0){
        final balance=await _db.customSelect(
          "SELECT ${customerDueSql('?1','?2')} AS due",
          variables:[Variable(d.shopId),Variable(customer)],
        ).getSingle();
        credit=balance.read<int>('due').clamp(0,due).toInt();
      }
      final refund=row.read<int>('paid')-row.read<int>('refunded');
      return (items:await _items(d.shopId,billId),maximumCredit:credit,
        maximumRefund:refund<0?0:refund);
    });
  }

  Future<List<ReturnLine>> receiptItems(String id) async {
    final d=await _setup.details();
    final rows=await _db.customSelect(
      '''SELECT ri.bill_item_id,i.product_name,i.unit_name,ri.quantity_milli,ri.amount
         FROM return_items ri JOIN bill_items i ON i.shop_id=ri.shop_id AND i.id=ri.bill_item_id
         JOIN returns r ON r.shop_id=ri.shop_id AND r.id=ri.return_id
         WHERE ri.shop_id=? AND ri.return_id=? AND r.status='confirmed'
         ORDER BY i.sort_order,ri.id''',
      variables:[Variable(d.shopId),Variable(id)],
    ).get();
    return rows.map((r)=>ReturnLine(r.read<String>('bill_item_id'),r.read<String>('product_name'),
      r.read<String>('unit_name'),r.read<int>('quantity_milli'),r.read<int>('amount'))).toList();
  }

  Future<String> save({
    required String billId,
    required Map<String,int> quantities,
    required int creditOffset,
    required List<LitePayment> refunds,
    String reason = '',
  }) async {
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    final requested = Map<String,int>.of(quantities);
    final payments = List<LitePayment>.of(refunds);
    if (requested.isEmpty || requested.length > 100 || creditOffset < 0 ||
        requested.values.any((v) => v <= 0 || v > 999999999) ||
        payments.length > 2 || payments.any((p) => p.amount <= 0 || p.amount > 99999999999)) {
      throw const FormatException('Return ki tafseel sahi likhein.');
    }
    final now = DateTime.now().toUtc();
    final timestamp = now.toIso8601String();
    final date = now.add(const Duration(hours:5)).toIso8601String().substring(0,10);
    return _db.transaction(() async {
      final shop = await _db.customSelect(
        '''SELECT s.connectivity_mode FROM shops s JOIN shop_devices d ON d.shop_id=s.id
           WHERE s.id=? AND d.id=? AND d.auth_user_id=?
             AND s.status='active' AND d.status='active' ''',
        variables: [Variable(d.shopId),Variable(d.deviceId),Variable(d.authUserId)],
      ).getSingleOrNull();
      if (shop == null) throw StateError('Shop ya device verify nahi hui.');
      final args = [Variable(d.shopId),Variable(billId)];
      final bill = await _db.customSelect(
        '''SELECT b.customer_id,b.total,b.version,
             coalesce((SELECT sum(amount) FROM bill_payments p WHERE p.shop_id=b.shop_id
               AND p.bill_id=b.id AND p.status='confirmed'),0) AS paid,
             coalesce((SELECT sum(credit_offset) FROM returns r WHERE r.shop_id=b.shop_id
               AND r.bill_id=b.id AND r.status='confirmed'),0) AS credited,
             coalesce((SELECT sum(amount) FROM refunds f WHERE f.shop_id=b.shop_id
               AND f.bill_id=b.id AND f.status='confirmed'),0) AS refunded,
             coalesce((SELECT sum(f.amount) FROM refunds f WHERE f.shop_id=b.shop_id AND f.bill_id=b.id AND f.return_id IS NULL AND f.status='confirmed'),0) AS correction_refunds
           FROM bills b WHERE b.shop_id=? AND b.id=? AND b.status='confirmed' ''',
        variables: args,
      ).getSingleOrNull();
      if (bill == null) throw StateError('Bill nahi mila.');
      final available = {for (final item in await _items(d.shopId,billId)) item.id:item};
      final returnId = _uuid.v4();
      final rows = <Map<String,Object?>>[];
      var total = 0;
      for (final entry in requested.entries) {
        final item = available[entry.key];
        if (item == null || entry.value > item.quantity) {
          throw StateError('Return quantity dobara check karein.');
        }
        final amount = item.amountFor(entry.value);
        total += amount;
        rows.add({
          'id':_uuid.v4(),'shop_id':d.shopId,'bill_id':billId,
          'return_id':returnId,'bill_item_id':entry.key,
          'quantity_milli':entry.value,'amount':amount,
          'created_at':timestamp,'updated_at':timestamp,
        });
      }
      final refunded = payments.fold<int>(0,(sum,p)=>sum+p.amount);
      if (total > 99999999999 || creditOffset + refunded > total) {
        throw const FormatException('Udhar adjustment aur refund wapsi se zyada nahi ho sakte.');
      }
      final customer = bill.readNullable<String>('customer_id');
      final billDue = bill.read<int>('total') - bill.read<int>('paid') + bill.read<int>('correction_refunds') - bill.read<int>('credited');
      if (refunded > bill.read<int>('paid') - bill.read<int>('refunded') ||
          creditOffset > (billDue < 0 ? 0 : billDue) ||
          (customer == null && creditOffset != 0)) {
        throw StateError('Refund ya udhar adjustment available raqam se zyada hai.');
      }
      if (creditOffset > 0 && customer != null) {
        final balance = await _db.customSelect(
          "SELECT ${customerDueSql('?1', '?2')} AS due",
          variables: [Variable(d.shopId),Variable(customer)],
        ).getSingle();
        if (creditOffset > balance.read<int>('due')) {
          throw StateError('Customer ka baqaya dobara check karein.');
        }
      }
      final returned = <String,Object?>{
        'id':returnId,'shop_id':d.shopId,'device_id':d.deviceId,'bill_id':billId,
        'business_date':date,'total':total,'credit_offset':creditOffset,
        'notes':reason.trim().isEmpty?null:reason.trim(),
        'created_at':timestamp,'updated_at':timestamp,
      };
      final money = <Map<String,Object?>>[
        for (final p in payments) {
          'id':_uuid.v4(),'shop_id':d.shopId,'device_id':d.deviceId,
          'bill_id':billId,'return_id':returnId,'business_date':date,
          'amount':p.amount,'payment_method':p.method.name,
          'created_at':timestamp,'updated_at':timestamp,
        },
      ];
      await _insert('returns',returned);
      for (final row in rows) { await _insert('return_items',row); }
      for (final row in money) { await _insert('refunds',row); }
      final version = bill.read<int>('version');
      await _db.customStatement(
        'UPDATE bills SET version=version+1,updated_at=? WHERE shop_id=? AND id=? AND version=?',
        [timestamp,d.shopId,billId,version],
      );
      {
        final payload = await compute(_encodeReturnPayload, <String, Object?>{
          'return':returned,'items':rows,'refunds':money,
          'expected_bill_version':version,
        });
        final operationId = _uuid.v4();
        if (shop.read<String>('connectivity_mode') != 'online_offline') {
          await OperationRecorder.recordOffline(
            _db, d.shopId, d.deviceId, operationId, 'create_return', returnId, payload, timestamp,
          );
        } else {
          await _insert('sync_outbox',{
          'id':operationId,'shop_id':d.shopId,'operation_type':'create_return',
          'entity_id':returnId,'payload':payload,'created_at':timestamp,
          });
        }
      }
      return returnId;
    });
  }

  static const _historyRows = '''SELECT r.id,r.bill_id,b.bill_number,r.business_date,r.created_at,r.notes,r.total,r.credit_offset,
         coalesce((SELECT sum(f.amount) FROM refunds f
           WHERE f.shop_id=r.shop_id AND f.return_id=r.id AND f.status='confirmed'),0) AS refunded
         FROM returns r JOIN bills b ON b.shop_id=r.shop_id AND b.id=r.bill_id
         WHERE r.shop_id=?1 AND r.status='confirmed'
           AND (instr(lower(b.bill_number),?2)>0 OR instr(lower(coalesce(r.notes,'')),?3)>0 OR (instr(lower(r.id),?4)>0 OR instr(lower('WAP-'||replace(r.business_date,'-','')||'-'||substr(replace(r.id,'-',''),1,6)),?4)>0))
           AND r.business_date>=coalesce(nullif(?5,''),'0000-01-01') AND r.business_date<=coalesce(nullif(?6,''),'9999-12-31')''';

  Future<HistoryDaySummary> historyPeriod({
    String search = '',
    String startDate = '',
    String endDate = '',
  }) async {
    final d = await _setup.details();
    final row = await _db.customSelect(
      '''SELECT count(*) AS entry_count,
          coalesce(sum(total),0) AS total,
          coalesce(sum(refunded),0) AS secondary
        FROM ($_historyRows)
''',
      variables: [Variable(d.shopId), Variable(search.trim().toLowerCase()), Variable(search.trim().toLowerCase()), Variable(search.trim().toLowerCase()), Variable(startDate), Variable(endDate)],
    ).getSingle();
    return HistoryDaySummary(
      date: '',
      count: row.read<int>('entry_count'),
      total: row.read<int>('total'),
      secondary: row.read<int>('secondary'),
    );
  }

  Future<List<HistoryDaySummary>> historyDays({
    String search = '',
    String startDate = '',
    String endDate = '',
    String? before,
  }) async {
    final d = await _setup.details();
    final rows = await _db.customSelect(
      '''SELECT business_date, count(*) AS entry_count,
          coalesce(sum(total),0) AS total,
          coalesce(sum(refunded),0) AS secondary
        FROM ($_historyRows)
        WHERE business_date<coalesce(nullif(?7,''),'9999-12-31')
        GROUP BY business_date ORDER BY business_date DESC LIMIT 31''',
      variables: [Variable(d.shopId), Variable(search.trim().toLowerCase()), Variable(search.trim().toLowerCase()), Variable(search.trim().toLowerCase()), Variable(startDate), Variable(endDate), Variable(before ?? '')],
    ).get();
    return rows.map((row) => HistoryDaySummary(
      date: row.read<String>('business_date'),
      count: row.read<int>('entry_count'),
      total: row.read<int>('total'),
      secondary: row.read<int>('secondary'),
    )).toList(growable: false);
  }

  Future<List<ReturnRecord>> list({String search='',int offset=0,int limit=40,String startDate='',String endDate=''}) async {
    final d = await _setup.details();
    final rows = await _db.customSelect(
      '''$_historyRows
         ORDER BY r.business_date DESC,r.created_at DESC,r.id LIMIT ?8 OFFSET ?7''',
      variables:[Variable(d.shopId),Variable(search.trim().toLowerCase()),
        Variable(search.trim().toLowerCase()),Variable(search.trim().toLowerCase()),
        Variable(startDate),Variable(endDate),Variable(offset<0?0:offset),Variable(limit.clamp(1,41).toInt())],
    ).get();
    return rows.map((r)=>ReturnRecord(r.read<String>('id'),r.read<String>('bill_id'),
      r.read<String>('bill_number'),r.read<String>('business_date'),
      r.readNullable<String>('notes')??'',r.read<int>('total'),
      r.read<int>('credit_offset'),r.read<int>('refunded'),
      r.read<int>('total')-r.read<int>('credit_offset')-r.read<int>('refunded'),
      createdAt:r.read<String>('created_at'))).toList();
  }

  Future<void> _insert(String table, Map<String,Object?> row) =>
      _db.customStatement(
        'INSERT INTO $table (${row.keys.join(',')}) VALUES (${List.filled(row.length,'?').join(',')})',
        row.values.toList(),
      );
}
