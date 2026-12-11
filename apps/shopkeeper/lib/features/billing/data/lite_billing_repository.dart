import 'dart:convert';

import 'package:flutter/foundation.dart' show compute;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/operation_recorder.dart';
import '../../../core/widgets/history_day_summary.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../khata/data/customer_due_query.dart';
import '../../products/models/product_item.dart';
import '../../subscription/data/license_write_guard.dart';
import '../models/bill.dart';
import '../models/lite_payment.dart';
import '../use_cases/allocate_payment.dart';

int _billSubtotal(List<BillLine> lines) {
  var total = 0;
  for (final line in lines) {
    total += line.total;
    if (total > 99999999999) {
      throw const FormatException('Bill ki raqam zyada hai.');
    }
  }
  return total;
}

Future<int> _calculateBillSubtotal(List<BillLine> lines) async =>
    lines.length <= 32 ? _billSubtotal(lines) : compute(_billSubtotal, lines);

String _encodeBillPayload(Map<String, Object?> payload) => jsonEncode(payload);

Map<String, dynamic> _historyObject(Object? value) {
  if (value is! String) return const {};
  try {
    final decoded = jsonDecode(value);
    return decoded is Map<String, dynamic> ? decoded : const {};
  } on FormatException {
    return const {};
  }
}

int? _historyInt(Object? value) => value is num ? value.toInt() : null;

List<ReceiptCorrectionItem> _historyItems(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is Map &&
          item['product_name'] is String &&
          (item['quantity_milli'] is num || item['quantity'] is num) &&
          (item['sale_rate'] is num || item['unit_rate'] is num))
        ReceiptCorrectionItem(
          item['product_name'] as String,
          item['unit_name']?.toString() ?? '',
          _historyInt(item['quantity_milli']) ??
              ((item['quantity'] as num) * 1000).round(),
          _historyInt(item['sale_rate']) ?? _historyInt(item['unit_rate'])!,
        ),
  ];
}

List<ReceiptCorrection> _decodeCorrections(List<Map<String, Object?>> rows) {
  return rows.map((row) {
    final before = _historyObject(row['before_data']);
    final after = _historyObject(row['after_data']);
    final extra = after['additional_payment'];
    final refund = after['correction_refund'];
    return ReceiptCorrection(
      date: receiptHistoryTime(row['created_at']?.toString() ?? ''),
      reason: row['reason']?.toString() ?? '',
      beforeTotal: _historyInt(before['total']),
      afterTotal: _historyInt(after['total']),
      beforeItems: _historyItems(before['items']),
      afterItems: _historyItems(after['items']),
      additional: extra is Map ? _historyInt(extra['amount']) ?? 0 : 0,
      refund: refund is Map ? _historyInt(refund['amount']) ?? 0 : 0,
    );
  }).toList();
}

class LiteBillingRepository {
  LiteBillingRepository(this._db, this._setup, this._guard);

  final AppDatabase _db;
  final ShopSetupService _setup;
  final LicenseWriteGuard _guard;
  static const _uuid = Uuid();

  Future<BillSummary> save({
    required List<BillLine> lines,
    required List<LitePayment> receipts,
    required int discount,
    String? customerId,
    String? heldId,
    Map<String, int> commissions = const {},
  }) async {
    final details = await _setup.details();
    await _guard.requireWrite(shopId: details.shopId);
    final shop = details.shopId;
    final device = details.deviceId;
    final now = DateTime.now().toUtc();
    final timestamp = now.toIso8601String();
    final date = now
        .add(const Duration(hours: 5))
        .toIso8601String()
        .substring(0, 10);
    final snapshots = List<BillLine>.of(lines);
    final payments = List<LitePayment>.of(receipts);
    final painterAmounts = Map<String, int>.of(commissions);
    const maxAmount = 99999999999;
    if (snapshots.isEmpty ||
        snapshots.length > 1000 ||
        painterAmounts.length > 100 ||
        discount < 0 ||
        snapshots.any(
          (line) =>
              line.quantity <= 0 ||
              line.quantity > 999999999 ||
              line.rate <= 0 ||
              line.rate > maxAmount ~/ 100 ||
              line.product.name.trim().isEmpty ||
              line.product.unit.trim().isEmpty,
        ) ||
        painterAmounts.values.any(
          (amount) => amount <= 0 || amount > maxAmount,
        )) {
      throw const FormatException('Bill ki tafseel sahi likhein.');
    }
    final subtotal = await _calculateBillSubtotal(snapshots);
    if (discount > subtotal) {
      throw const FormatException('Discount bill se zyada nahi ho sakta.');
    }
    final total = subtotal - discount;
    return _db.transaction(() async {
      final actor = await _db
          .customSelect(
            '''SELECT w.id,w.name,s.next_bill_sequence,d.device_code,
                  sh.connectivity_mode
           FROM local_device_state s
           JOIN shop_devices d ON d.id=s.device_id
           JOIN shops sh ON sh.id=d.shop_id
           JOIN workers w ON w.id=s.last_selected_worker_id AND w.shop_id=d.shop_id
           WHERE d.id=? AND d.shop_id=? AND d.auth_user_id=?
             AND d.status='active' AND sh.status='active' AND w.status='active' ''',
            variables: [
              Variable(device),
              Variable(shop),
              Variable(details.authUserId),
            ],
          )
          .getSingleOrNull();
      if (actor == null) throw StateError('Worker dobara select karein.');
      final worker = actor.read<String>('id');
      final workerName = actor.read<String>('name');
      final sequence = actor.read<int>('next_bill_sequence');
      final number =
          '${actor.read<String>('device_code')}-${sequence.toString().padLeft(6, '0')}';
      String? customerName;
      String? customerPhone;
      var previousDue = 0;
      if (customerId != null) {
        final customer = await _db
            .customSelect(
              '''SELECT name,phone FROM customers
             WHERE shop_id=? AND id=? AND is_active=1''',
              variables: [Variable(shop), Variable(customerId)],
            )
            .getSingleOrNull();
        if (customer == null) {
          throw StateError('Customer dobara select karein.');
        }
        customerName = customer.read<String>('name');
        customerPhone = customer.read<String>('phone');
        final due = await _db
            .customSelect(
              "SELECT ${customerDueSql('?1', '?2')} AS due",
              variables: [Variable(shop), Variable(customerId)],
            )
            .getSingle();
        previousDue = due.read<int>('due');
        if (previousDue < 0) {
          throw StateError('Customer ka baqaya check karein.');
        }
      }
      final allocation = allocatePayment(
        total: total,
        previousDue: previousDue,
        registeredCustomer: customerId != null,
        receipts: payments,
      );
      final billId = heldId ?? _uuid.v4();
      if (heldId != null) {
        final held = await _db
            .customSelect(
              "SELECT id FROM bills WHERE shop_id=? AND device_id=? AND id=? AND status='held'",
              variables: [Variable(shop), Variable(device), Variable(heldId)],
            )
            .getSingleOrNull();
        if (held == null) throw StateError('Held bill nahi mila.');
      }
      final bill = <String, Object?>{
        'id': billId,
        'shop_id': shop,
        'worker_id': worker,
        'worker_name': workerName,
        'device_id': device,
        'business_date': date,
        'bill_number': number,
        'customer_id': customerId,
        'customer_name': customerName,
        'customer_phone': customerPhone,
        'status': 'confirmed',
        'confirmed_at': timestamp,
        'subtotal': subtotal,
        'discount': discount,
        'total': total,
        'previous_due': previousDue,
        'created_at': timestamp,
        'updated_at': timestamp,
      };
      final items = <Map<String, Object?>>[];
      final sale = <Map<String, Object?>>[];
      final recovery = <Map<String, Object?>>[];
      final earned = <Map<String, Object?>>[];
      Map<String, Object?> transactionRow() => {
        'id': _uuid.v4(),
        'shop_id': shop,
        'device_id': device,
        'business_date': date,
        'created_at': timestamp,
        'updated_at': timestamp,
      };
      for (var i = 0; i < snapshots.length; i++) {
        final line = snapshots[i];
        final product = line.product;
        if (product.id.isNotEmpty) {
          final variant = await _db
              .customSelect(
                'SELECT id FROM product_variants WHERE shop_id=? AND id=? AND is_active=1',
                variables: [Variable(shop), Variable(product.id)],
              )
              .getSingleOrNull();
          if (variant == null) {
            throw StateError('Product dobara select karein.');
          }
        }
        items.add({
          'id': _uuid.v4(),
          'shop_id': shop,
          'bill_id': billId,
          'product_variant_id': product.id.isEmpty ? null : product.id,
          'product_name': product.name,
          'brand_name': product.brand,
          'size': product.size,
          'color': product.color,
          'grade': product.grade,
          'unit_name': product.unit,
          'quantity_milli': line.quantity,
          'sale_rate': line.rate,
          'total_amount': line.total,
          'sort_order': i,
          'created_at': timestamp,
          'updated_at': timestamp,
        });
      }
      for (final payment in allocation.sale) {
        sale.add({
          ...transactionRow(),
          'bill_id': billId,
          'amount': payment.amount,
          'payment_method': payment.method.name,
        });
      }
      for (final payment in allocation.recovery) {
        recovery.add({
          ...transactionRow(),
          'customer_id': customerId,
          'amount': payment.amount,
          'payment_method': payment.method.name,
          'source_bill_id': billId,
        });
      }
      for (final entry in painterAmounts.entries) {
        final painter = await _db
            .customSelect(
              'SELECT id FROM painters WHERE shop_id=? AND id=? AND is_active=1',
              variables: [Variable(shop), Variable(entry.key)],
            )
            .getSingleOrNull();
        if (painter == null) throw StateError('Painter dobara select karein.');
        earned.add({
          ...transactionRow(),
          'bill_id': billId,
          'painter_id': entry.key,
          'amount': entry.value,
        });
      }
      if (heldId == null) {
        await _insert('bills', bill);
      } else {
        final values = Map<String, Object?>.of(bill)
          ..remove('id')
          ..remove('shop_id')
          ..remove('created_at');
        await _db.customStatement(
          "UPDATE bills SET ${values.keys.map((key) => '$key=?').join(',')},version=1 WHERE shop_id=? AND device_id=? AND id=? AND status='held'",
          [...values.values, shop, device, heldId],
        );
        await _db.customStatement(
          'DELETE FROM bill_items WHERE shop_id=? AND bill_id=?',
          [shop, heldId],
        );
      }
      for (final row in items) {
        await _insert('bill_items', row);
      }
      for (final row in sale) {
        await _insert('bill_payments', row);
      }
      for (final row in recovery) {
        await _insert('customer_payments', row);
      }
      for (final row in earned) {
        await _insert('painter_commissions', row);
      }
      await _db.customStatement(
        'UPDATE local_device_state SET next_bill_sequence=? WHERE device_id=?',
        [sequence + 1, device],
      );
      {
        final payload = await compute(_encodeBillPayload, <String, Object?>{
          'bill': bill,
          'items': items,
          'payments': sale,
          'recoveries': recovery,
          'commissions': earned,
        });
        final operationId = _uuid.v4();
        if (actor.read<String>('connectivity_mode') != 'online_offline') {
          await OperationRecorder.recordOffline(
            _db, shop, device, operationId, 'confirm_bill', billId, payload, timestamp,
          );
        } else {
          await _insert('sync_outbox', {
          'id': operationId,
          'shop_id': shop,
          'operation_type': 'confirm_bill',
          'entity_id': billId,
          'payload': payload,
          'created_at': timestamp,
          });
        }
      }
      return BillSummary(
        id: billId,
        number: number,
        date: date,
        customer: customerName ?? '',
        total: total,
        paid: allocation.salePaid,
        confirmedAt: now,
        customerPhone: customerPhone ?? '',
        previousDue: customerId == null ? null : previousDue,
        oldRecovery: allocation.recovered,
      );
    });
  }

  Future<void> hold(List<BillLine> lines, {String? heldId}) async {
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    final snapshots = List<BillLine>.of(lines);
    if (snapshots.isEmpty ||
        snapshots.any(
          (line) =>
              line.quantity <= 0 ||
              line.quantity > 999999999 ||
              line.rate <= 0 ||
              line.rate > 999999999 ||
              line.product.name.trim().isEmpty ||
              line.product.unit.trim().isEmpty,
        )) {
      throw const FormatException('Bill ki tafseel sahi likhein.');
    }
    final subtotal = await _calculateBillSubtotal(snapshots);
    final now = DateTime.now().toUtc();
    final timestamp = now.toIso8601String();
    final date = now
        .add(const Duration(hours: 5))
        .toIso8601String()
        .substring(0, 10);
    await _db.transaction(() async {
      final actor = await _db
          .customSelect(
            '''SELECT w.id,w.name FROM local_device_state s
           JOIN shop_devices d ON d.id=s.device_id
           JOIN shops sh ON sh.id=d.shop_id
           JOIN workers w ON w.id=s.last_selected_worker_id AND w.shop_id=d.shop_id
           WHERE d.id=? AND d.shop_id=? AND d.auth_user_id=?
             AND d.status='active' AND sh.status='active' AND w.status='active' ''',
            variables: [
              Variable(d.deviceId),
              Variable(d.shopId),
              Variable(d.authUserId),
            ],
          )
          .getSingleOrNull();
      if (actor == null) throw StateError('Worker dobara select karein.');
      final id = heldId ?? _uuid.v4();
      if (heldId == null) {
        await _insert('bills', {
          'id': id,
          'shop_id': d.shopId,
          'device_id': d.deviceId,
          'worker_id': actor.read<String>('id'),
          'worker_name': actor.read<String>('name'),
          'business_date': date,
          'status': 'held',
          'subtotal': subtotal,
          'total': subtotal,
          'created_at': timestamp,
          'updated_at': timestamp,
        });
      } else {
        final existing = await _db
            .customSelect(
              "SELECT id FROM bills WHERE shop_id=? AND device_id=? AND id=? AND status='held'",
              variables: [
                Variable(d.shopId),
                Variable(d.deviceId),
                Variable(id),
              ],
            )
            .getSingleOrNull();
        if (existing == null) throw StateError('Held bill nahi mila.');
        await _db.customStatement(
          "UPDATE bills SET subtotal=?,total=?,updated_at=?,version=version+1 WHERE shop_id=? AND device_id=? AND id=? AND status='held'",
          [subtotal, subtotal, timestamp, d.shopId, d.deviceId, id],
        );
        await _db.customStatement(
          'DELETE FROM bill_items WHERE shop_id=? AND bill_id=?',
          [d.shopId, id],
        );
      }
      for (var i = 0; i < snapshots.length; i++) {
        final line = snapshots[i];
        final product = line.product;
        if (product.id.isNotEmpty) {
          final variant = await _db
              .customSelect(
                'SELECT id FROM product_variants WHERE shop_id=? AND id=? AND is_active=1',
                variables: [Variable(d.shopId), Variable(product.id)],
              )
              .getSingleOrNull();
          if (variant == null) {
            throw StateError('Product dobara select karein.');
          }
        }
        await _insert('bill_items', {
          'id': _uuid.v4(),
          'shop_id': d.shopId,
          'bill_id': id,
          'product_variant_id': product.id.isEmpty ? null : product.id,
          'product_name': product.name,
          'brand_name': product.brand,
          'size': product.size,
          'color': product.color,
          'grade': product.grade,
          'unit_name': product.unit,
          'quantity_milli': line.quantity,
          'sale_rate': line.rate,
          'total_amount': line.total,
          'sort_order': i,
          'created_at': timestamp,
          'updated_at': timestamp,
        });
      }
    });
  }

  Future<List<HeldBillSummary>> heldBills({int offset = 0}) async {
    final d = await _setup.details();
    final rows = await _db
        .customSelect(
          '''SELECT b.id,b.updated_at,b.total,
           (SELECT count(*) FROM bill_items i WHERE i.shop_id=b.shop_id AND i.bill_id=b.id) AS item_count,
           (SELECT product_name FROM bill_items i WHERE i.shop_id=b.shop_id AND i.bill_id=b.id ORDER BY sort_order,id LIMIT 1) AS first_item
         FROM bills b WHERE b.shop_id=? AND b.device_id=? AND b.status='held'
         ORDER BY b.updated_at DESC,b.id LIMIT 50 OFFSET ?''',
          variables: [
            Variable(d.shopId),
            Variable(d.deviceId),
            Variable(offset < 0 ? 0 : offset),
          ],
        )
        .get();
    return rows
        .map(
          (row) => HeldBillSummary(
            id: row.read<String>('id'),
            updatedAt: DateTime.parse(row.read<String>('updated_at')),
            total: row.read<int>('total'),
            itemCount: row.read<int>('item_count'),
            firstItem: row.readNullable<String>('first_item') ?? '',
          ),
        )
        .toList();
  }

  Future<HeldBill> loadHeld(String id) async {
    final d = await _setup.details();
    return _db.transaction(() async {
      final row = await _db
          .customSelect(
            "SELECT id,business_date,total FROM bills WHERE shop_id=? AND device_id=? AND id=? AND status='held'",
            variables: [Variable(d.shopId), Variable(d.deviceId), Variable(id)],
          )
          .getSingleOrNull();
      if (row == null) throw StateError('Held bill nahi mila.');
      return HeldBill(
        id,
        row.read<String>('business_date'),
        row.read<int>('total'),
        await _lines(d.shopId, id),
      );
    });
  }

  Future<void> deleteHeld(String id) async {
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    await _db.transaction(() async {
      final row = await _db
          .customSelect(
            "SELECT id FROM bills WHERE shop_id=? AND device_id=? AND id=? AND status='held'",
            variables: [Variable(d.shopId), Variable(d.deviceId), Variable(id)],
          )
          .getSingleOrNull();
      if (row == null) throw StateError('Held bill nahi mila.');
      await _db.customStatement(
        'DELETE FROM bill_items WHERE shop_id=? AND bill_id=?',
        [d.shopId, id],
      );
      await _db.customStatement(
        "DELETE FROM bills WHERE shop_id=? AND device_id=? AND id=? AND status='held'",
        [d.shopId, d.deviceId, id],
      );
    });
  }

  static const _historyPaid =
      '''coalesce((SELECT sum(p.amount) FROM bill_payments p
            WHERE p.shop_id=b.shop_id AND p.bill_id=b.id AND p.status='confirmed'),0)
          -coalesce((SELECT sum(f.amount) FROM refunds f WHERE f.shop_id=b.shop_id AND f.bill_id=b.id AND f.return_id IS NULL AND f.status='confirmed'),0)''';

  static const _historyRecovery =
      '''coalesce((SELECT sum(p.amount) FROM customer_payments p
            WHERE p.shop_id=b.shop_id AND p.source_bill_id=b.id AND p.status='confirmed'),0)''';

  static const _historyRows =
      '''SELECT * FROM (
        SELECT b.shop_id,b.id,b.bill_number,b.business_date,b.customer_name,b.customer_phone,
          b.total,b.status,b.confirmed_at,b.previous_due,
          $_historyPaid AS paid
        FROM bills b WHERE b.shop_id=?1 AND b.status IN ('confirmed','cancelled')
          AND (?2='' OR instr(lower(b.bill_number),?2)>0 OR
            instr(lower(coalesce(b.customer_name,'')),?2)>0 OR instr(coalesce(b.customer_phone,''),?2)>0)
          AND b.business_date>=coalesce(nullif(?3,''),'0000-01-01') AND b.business_date<=coalesce(nullif(?4,''),'9999-12-31')
      ) WHERE (?5='all' OR (?5='cancelled' AND status='cancelled') OR
        (status='confirmed' AND ((?5='paid' AND paid>=total) OR (?5='due' AND paid<total))))''';

  Future<HistoryDaySummary> historyPeriod({
    String search = '',
    String startDate = '',
    String endDate = '',
    String status = 'all',
  }) async {
    final d = await _setup.details();
    final row = await _db
        .customSelect(
          '''SELECT count(*) AS entry_count,
          count(CASE WHEN status='confirmed' THEN 1 END) AS bill_count,
          coalesce(sum(CASE WHEN status='confirmed' THEN total ELSE 0 END),0) AS total,
          coalesce(sum(CASE WHEN status='confirmed' THEN paid ELSE 0 END),0) AS secondary
        FROM ($_historyRows)
''',
          variables: [
            Variable(d.shopId),
            Variable(search.trim().toLowerCase()),
            Variable(startDate),
            Variable(endDate),
            Variable(status),
          ],
        )
        .getSingle();
    return HistoryDaySummary(
      date: '',
      count: row.read<int>('entry_count'),
      billCount: row.read<int>('bill_count'),
      total: row.read<int>('total'),
      secondary: row.read<int>('secondary'),
    );
  }

  Future<List<HistoryDaySummary>> historyDays({
    String search = '',
    String startDate = '',
    String endDate = '',
    String status = 'all',
    String? before,
  }) async {
    final d = await _setup.details();
    final rows = await _db
        .customSelect(
          '''SELECT business_date, count(*) AS entry_count,
          count(CASE WHEN status='confirmed' THEN 1 END) AS bill_count,
          coalesce(sum(CASE WHEN status='confirmed' THEN total ELSE 0 END),0) AS total,
          coalesce(sum(CASE WHEN status='confirmed' THEN paid ELSE 0 END),0) AS secondary
        FROM ($_historyRows)
        WHERE business_date<coalesce(nullif(?6,''),'9999-12-31')
        GROUP BY business_date ORDER BY business_date DESC LIMIT 31''',
          variables: [
            Variable(d.shopId),
            Variable(search.trim().toLowerCase()),
            Variable(startDate),
            Variable(endDate),
            Variable(status),
            Variable(before ?? ''),
          ],
        )
        .get();
    return rows
        .map(
          (row) => HistoryDaySummary(
            date: row.read<String>('business_date'),
            count: row.read<int>('entry_count'),
            billCount: row.read<int>('bill_count'),
            total: row.read<int>('total'),
            secondary: row.read<int>('secondary'),
          ),
        )
        .toList(growable: false);
  }

  Future<List<BillSummary>> recent({
    String search = '',
    int offset = 0,
    int limit = 30,
    String startDate = '',
    String endDate = '',
    String status = 'all',
  }) async {
    final d = await _setup.details();
    final rows = await _db
        .customSelect(
          '''WITH page AS MATERIALIZED (
        SELECT shop_id,id,bill_number,business_date,customer_name,customer_phone,
          total,status,confirmed_at,previous_due
        FROM ($_historyRows)
        ORDER BY business_date DESC,confirmed_at DESC,id DESC LIMIT ?7 OFFSET ?6
      )
      SELECT b.id,b.bill_number,b.business_date,b.customer_name,b.customer_phone,
        b.total,b.status,b.confirmed_at,b.previous_due,
        $_historyPaid AS paid, $_historyRecovery AS recovery
      FROM page b ORDER BY business_date DESC,confirmed_at DESC,id DESC''',
          variables: [
            Variable(d.shopId),
            Variable(search.trim().toLowerCase()),
            Variable(startDate),
            Variable(endDate),
            Variable(status),
            Variable(offset < 0 ? 0 : offset),
            Variable(limit.clamp(1, 31).toInt()),
          ],
        )
        .get();
    return rows
        .map(
          (r) => BillSummary(
            id: r.read<String>('id'),
            number: r.read<String>('bill_number'),
            date: r.read<String>('business_date'),
            customer: r.readNullable<String>('customer_name') ?? '',
            customerPhone: r.readNullable<String>('customer_phone') ?? '',
            total: r.read<int>('total'),
            paid: r.read<int>('paid'),
            oldRecovery: r.read<int>('recovery'),
            previousDue: r.readNullable<String>('customer_name') == null
                ? null
                : r.read<int>('previous_due'),
            confirmedAt: DateTime.tryParse(
              r.readNullable<String>('confirmed_at') ?? '',
            ),
            cancelled: r.read<String>('status') == 'cancelled',
          ),
        )
        .toList();
  }

  Future<BillReceipt> receipt(String id) async {
    final d = await _setup.details();
    return _db.transaction(() async {
      final args = [Variable(d.shopId), Variable(id)];
      final row = await _db.customSelect(
        '''SELECT b.*,s.name AS shop_name,s.phone AS shop_phone
           FROM bills b JOIN shops s ON s.id=b.shop_id
           WHERE b.shop_id=? AND b.id=? AND b.status IN ('confirmed','cancelled')''',
        variables: args,
      ).getSingleOrNull();
      if (row == null) throw StateError('Bill nahi mila.');
      final paymentRows = await _db.customSelect(
        '''SELECT payment_method,amount,status,0 AS recovery,created_at,id
           FROM bill_payments WHERE shop_id=?1 AND bill_id=?2
           UNION ALL
           SELECT payment_method,amount,status,1 AS recovery,created_at,id
           FROM customer_payments WHERE shop_id=?1 AND source_bill_id=?2
           UNION ALL
           SELECT payment_method,-amount,status,2 AS recovery,created_at,id
           FROM refunds WHERE shop_id=?1 AND bill_id=?2 AND return_id IS NULL
           ORDER BY recovery,created_at,id''',
        variables: args,
      ).get();
      var paid = 0;
      var recovered = 0;
      final payments = <ReceiptPayment>[];
      for (final payment in paymentRows) {
        final amount = payment.read<int>('amount');
        final recovery = payment.read<int>('recovery') == 1;
        final status = payment.read<String>('status');
        if (status == 'confirmed') {
          if (recovery) {
            recovered += amount;
          } else {
            paid += amount;
          }
        }
        final method = payment.read<String>('payment_method') == 'cash'
            ? 'Cash'
            : 'Online';
        payments.add(
          ReceiptPayment(
            recovery
                ? '$method - Purana udhar'
                : amount < 0
                ? '$method - Correction refund'
                : method,
            amount,
            status,
            createdAt: payment.read<String>('created_at'),
          ),
        );
      }
      final earned = await _db.customSelect(
        '''SELECT p.name,c.amount FROM painter_commissions c
           JOIN painters p ON p.shop_id=c.shop_id AND p.id=c.painter_id
           WHERE c.shop_id=? AND c.bill_id=? AND c.status='confirmed' ORDER BY c.id''',
        variables: args,
      ).get();
      final customerId = row.readNullable<String>('customer_id');
      final currentDue = customerId == null
          ? null
          : (await _db
                    .customSelect(
                      "SELECT ${customerDueSql('?1', '?2')} AS due",
                      variables: [Variable(d.shopId), Variable(customerId)],
                    )
                    .getSingle())
                .read<int>('due');
      final auditRows = await _db.customSelect(r'''SELECT a.before_data,a.after_data,a.reason,a.created_at FROM audit_history a
           WHERE a.shop_id=?1 AND a.entity_id=?2 AND a.entity_type='bill' AND a.action='correct_bill'
           AND NOT EXISTS(SELECT 1 FROM sync_outbox o WHERE o.shop_id=a.shop_id AND o.entity_id=a.entity_id
             AND o.status='synced' AND o.last_error='RESOLVED_CLOUD'
               AND EXISTS(SELECT 1 FROM audit_history ar WHERE ar.shop_id=o.shop_id AND ar.id=o.id
                 AND ar.action='resolve_cloud_cash_correction')
             AND json_extract(CASE WHEN json_valid(o.payload) THEN o.payload ELSE '{}' END,'$.audit_id')=a.id)
           ORDER BY a.created_at,a.id''', variables: args).get();
      final corrections = await compute(
        _decodeCorrections,
        auditRows.map((r) => r.data).toList(),
      );
      final returnRows = await _db.customSelect('''SELECT r.id,r.business_date,r.created_at,r.total,r.credit_offset,r.notes,
           coalesce((SELECT sum(f.amount) FROM refunds f
             WHERE f.shop_id=r.shop_id AND f.return_id=r.id AND f.status='confirmed'),0) AS refunded
           FROM returns r WHERE r.shop_id=?1 AND r.bill_id=?2 AND r.status='confirmed'
           ORDER BY r.created_at,r.id''', variables: args).get();
      final returnedItems = <String, List<ReceiptReturnedItem>>{};
      if (returnRows.isNotEmpty) {
        final itemRows = await _db.customSelect(
          '''SELECT ri.return_id,i.id,i.product_name,i.unit_name,
             i.quantity_milli AS sold,ri.quantity_milli,ri.amount
             FROM return_items ri
             JOIN returns r ON r.shop_id=ri.shop_id AND r.id=ri.return_id
             JOIN bill_items i ON i.shop_id=ri.shop_id AND i.id=ri.bill_item_id
             WHERE r.shop_id=?1 AND r.bill_id=?2 AND r.status='confirmed'
             ORDER BY i.sort_order,ri.id''',
          variables: args,
        ).get();
        for (final item in itemRows) {
          returnedItems
              .putIfAbsent(item.read<String>('return_id'), () => [])
              .add(
                ReceiptReturnedItem(
                  item.read<String>('id'),
                  item.read<String>('product_name'),
                  item.read<String>('unit_name'),
                  item.read<int>('sold'),
                  item.read<int>('quantity_milli'),
                  item.read<int>('amount'),
                ),
              );
        }
      }
      final returns = returnRows.map((r) {
        final id = r.read<String>('id');
        final date = r.read<String>('business_date');
        return ReceiptReturn(
          reference:
              'WAP-${date.replaceAll('-', '')}-${id.replaceAll('-', '').substring(0, 6).toUpperCase()}',
          date: date,
          createdAt: r.read<String>('created_at'),
          reason: r.readNullable<String>('notes') ?? '',
          total: r.read<int>('total'),
          credit: r.read<int>('credit_offset'),
          refund: r.read<int>('refunded'),
          items: returnedItems[id] ?? const [],
        );
      }).toList();
      return BillReceipt(
        corrections: corrections,
        returns: returns,
        customerCurrentDue: currentDue,
        summary: BillSummary(
          id: id,
          number: row.read<String>('bill_number'),
          date: row.read<String>('business_date'),
          customer: row.readNullable<String>('customer_name') ?? '',
          customerPhone: row.readNullable<String>('customer_phone') ?? '',
          total: row.read<int>('total'),
          paid: paid,
          oldRecovery: recovered,
          previousDue: customerId == null
              ? null
              : row.read<int>('previous_due'),
          cancelled: row.read<String>('status') == 'cancelled',
          confirmedAt: DateTime.tryParse(
            row.readNullable<String>('confirmed_at') ?? '',
          ),
        ),
        shop: row.read<String>('shop_name'),
        worker: row.read<String>('worker_name'),
        phone: row.read<String>('shop_phone'),
        lines: await _lines(d.shopId, id),
        payments: payments,
        subtotal: row.read<int>('subtotal'),
        discount: row.read<int>('discount'),
        version: row.read<int>('version'),
        commissions: earned
            .map(
              (r) => ReceiptCommission(
                r.read<String>('name'),
                r.read<int>('amount'),
              ),
            )
            .toList(),
      );
    });
  }

  Future<void> correctBill(
    String id, {
    required int version,
    required int discount,
    List<BillLine>? lines,
    LitePayment? additional,
    LitePayment? refund,
    String? reason,
  }) => _changeBill(
    id,
    version: version,
    discount: discount,
    lines: lines,
    additional: additional,
    refund: refund,
    reason: reason,
  );

  Future<void> cancelBill(
    String id, {
    required int version,
    required String reason,
  }) => _changeBill(id, version: version, reason: reason);

  Future<void> _changeBill(
    String id, {
    required int version,
    int? discount,
    List<BillLine>? lines,
    LitePayment? additional,
    LitePayment? refund,
    String? reason,
  }) async {
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    final cancel = discount == null;
    final extra = additional?.amount ?? 0;
    final refundAmount = refund?.amount ?? 0;
    if ((additional != null && (extra <= 0 || extra > 99999999999)) ||
        (refund != null && (refundAmount <= 0 || refundAmount > 99999999999)) ||
        (extra > 0 && refundAmount > 0) ||
        (cancel && (extra > 0 || refundAmount > 0))) {
      throw const FormatException('Payment adjustment check karein.');
    }
    final note = reason?.trim();
    if ((note?.length ?? 0) > 300) {
      throw const FormatException('Wajah 300 haroof se zyada nahi ho sakti.');
    }
    final snapshots = lines == null ? null : List<BillLine>.of(lines);
    if (snapshots != null &&
        (cancel ||
            snapshots.isEmpty ||
            snapshots.length > 1000 ||
            snapshots.any(
              (line) =>
                  line.quantity <= 0 ||
                  line.quantity > 999999999 ||
                  line.rate <= 0 ||
                  line.rate > 999999999 ||
                  line.product.name.trim().isEmpty ||
                  line.product.name.trim().length > 300 ||
                  line.product.unit.trim().isEmpty ||
                  line.product.unit.trim().length > 120,
            ))) {
      throw const FormatException('Bill ki tafseel sahi likhein.');
    }
    final updatedSubtotal = snapshots == null
        ? null
        : await _calculateBillSubtotal(snapshots);
    if (cancel && (note == null || note.isEmpty)) {
      throw const FormatException('Bill cancel karne ki wajah likhein.');
    }
    final clock = DateTime.now().toUtc();
    final now = clock.toIso8601String();
    final adjustmentDate = clock
        .add(const Duration(hours: 5))
        .toIso8601String()
        .substring(0, 10);
    await _db.transaction(() async {
      final shop = await _db
          .customSelect(
            '''SELECT s.connectivity_mode FROM shops s
           JOIN shop_devices d ON d.shop_id=s.id
           WHERE s.id=? AND d.id=? AND d.auth_user_id=?
             AND s.status='active' AND d.status='active' ''',
            variables: [
              Variable(d.shopId),
              Variable(d.deviceId),
              Variable(d.authUserId),
            ],
          )
          .getSingleOrNull();
      if (shop == null) throw StateError('Shop ya device verify nahi hui.');
      final args = [Variable(d.shopId), Variable(id)];
      final bill = await _db
          .customSelect(
            "SELECT * FROM bills WHERE shop_id=? AND id=? AND status='confirmed'",
            variables: args,
          )
          .getSingleOrNull();
      if (bill == null || bill.read<int>('version') != version) {
        throw StateError('Bill dobara load karein.');
      }
      final linked = await _db.customSelect(
        '''SELECT
          coalesce((SELECT sum(amount) FROM bill_payments
            WHERE shop_id=?1 AND bill_id=?2 AND status='confirmed'),0) AS paid,
          (SELECT count(*) FROM returns WHERE shop_id=?1 AND bill_id=?2) AS returned,
          (SELECT count(*) FROM refunds WHERE shop_id=?1 AND bill_id=?2 AND return_id IS NOT NULL) AS refunded,
          coalesce((SELECT sum(amount) FROM refunds WHERE shop_id=?1 AND bill_id=?2 AND return_id IS NULL AND status='confirmed'),0) AS correction_refunds,
          (SELECT count(*) FROM painter_commissions WHERE shop_id=?1
            AND bill_id=?2 AND status='confirmed' AND amount>0) AS commissions''',
        variables: args,
      ).getSingle();
      if (linked.read<int>('returned') != 0 ||
          linked.read<int>('refunded') != 0) {
        throw StateError(
          'Return ya refund wale bill ki correction available nahi.',
        );
      }
      if (cancel && linked.read<int>('commissions') != 0) {
        throw StateError('Commission wala bill cancel nahi ho sakta.');
      }
      final grossPaid = linked.read<int>('paid');
      final paid = grossPaid - linked.read<int>('correction_refunds');
      if (cancel && grossPaid > 0) {
        throw StateError('Payment history wala bill cancel nahi ho sakta.');
      }
      final oldTotal = bill.read<int>('total');
      final subtotal = updatedSubtotal ?? bill.read<int>('subtotal');
      if (discount != null && (discount < 0 || discount > subtotal)) {
        throw const FormatException('Discount sahi likhein.');
      }
      final newTotal = cancel ? 0 : subtotal - discount;
      if (paid < 0 ||
          refundAmount != (paid > newTotal ? paid - newTotal : 0) ||
          extra > (newTotal > paid ? newTotal - paid : 0)) {
        throw StateError('Payment adjustment dobara check karein.');
      }
      final adjustedPaid = paid + extra - refundAmount;
      final customer = bill.readNullable<String>('customer_id');
      if (!cancel && customer == null && newTotal != adjustedPaid) {
        throw StateError('Cash customer ka bill poora ada karein.');
      }
      if (customer != null) {
        final due = await _db
            .customSelect(
              "SELECT ${customerDueSql('?1', '?2')} AS due",
              variables: [Variable(d.shopId), Variable(customer)],
            )
            .getSingle();
        if (due.read<int>('due') + newTotal - oldTotal - extra + refundAmount <
            0) {
          throw StateError('Customer ki wasooli pehle check karein.');
        }
      }
      if (!cancel &&
          snapshots == null &&
          discount == bill.read<int>('discount') &&
          extra == 0 &&
          refundAmount == 0) {
        return;
      }
      final adjustment = <String, Object?>{
        if (extra > 0 || refundAmount > 0) ...{
          'id': _uuid.v4(),
          'shop_id': d.shopId,
          'device_id': d.deviceId,
          'bill_id': id,
          'amount': extra > 0 ? extra : refundAmount,
          'payment_method': (additional ?? refund)!.method.name,
          'business_date': adjustmentDate,
          'created_at': now,
          'updated_at': now,
          'notes': 'Sale correction',
        },
      };
      if (adjustment.isNotEmpty &&
          adjustmentDate.compareTo(bill.read<String>('business_date')) < 0) {
        throw StateError('Payment ki tareekh check karein.');
      }
      final replacement = <Map<String, Object?>>[];
      final previousItems = snapshots == null
          ? null
          : (await _db
                    .customSelect(
                      'SELECT * FROM bill_items WHERE shop_id=? AND bill_id=? ORDER BY sort_order,id',
                      variables: args,
                    )
                    .get())
                .map((row) => row.data)
                .toList();
      if (snapshots != null) {
        for (var i = 0; i < snapshots.length; i++) {
          final line = snapshots[i];
          final product = line.product;
          replacement.add({
            'id': _uuid.v4(),
            'shop_id': d.shopId,
            'bill_id': id,
            'product_variant_id': product.id.isEmpty ? null : product.id,
            'product_name': product.name,
            'brand_name': product.brand,
            'size': product.size,
            'color': product.color,
            'grade': product.grade,
            'unit_name': product.unit,
            'quantity_milli': line.quantity,
            'sale_rate': line.rate,
            'total_amount': line.total,
            'sort_order': i,
            'created_at': now,
            'updated_at': now,
          });
        }
      }
      final changes = <String, Object?>{
        if (cancel) ...{
          'status': 'cancelled',
          'cancelled_at': now,
          'cancellation_reason': note,
        } else ...{
          if (snapshots != null) 'subtotal': subtotal,
          'discount': discount,
          'total': newTotal,
        },
        'updated_at': now,
        'version': version + 1,
      };
      await _db.customStatement(
        "UPDATE bills SET ${changes.keys.map((key) => '$key=?').join(',')} WHERE shop_id=? AND id=? AND version=? AND status='confirmed'",
        [...changes.values, d.shopId, id, version],
      );
      if (snapshots != null) {
        await _db.customStatement(
          'DELETE FROM bill_items WHERE shop_id=? AND bill_id=?',
          [d.shopId, id],
        );
        for (final row in replacement) {
          await _insert('bill_items', row);
        }
      }
      if (extra > 0) await _insert('bill_payments', adjustment);
      if (refundAmount > 0) await _insert('refunds', adjustment);
      final before = <String, Object?>{
        'status': 'confirmed',
        'subtotal': bill.read<int>('subtotal'),
        'items': ?previousItems,
        'discount': bill.read<int>('discount'),
        'total': oldTotal,
        'version': version,
      };
      final action = cancel ? 'cancel_bill' : 'correct_bill';
      final auditId = _uuid.v4();
      await _insert('audit_history', {
        'id': auditId,
        'shop_id': d.shopId,
        'device_id': d.deviceId,
        'entity_type': 'bill',
        'entity_id': id,
        'action': action,
        'before_data': await compute(_encodeBillPayload, before),
        'after_data': await compute(_encodeBillPayload, <String, Object?>{
          ...changes,
          if (snapshots != null) 'items': replacement,
          if (extra > 0) 'additional_payment': adjustment,
          if (refundAmount > 0) 'correction_refund': adjustment,
        }),
        'reason': note,
        'created_at': now,
        'updated_at': now,
      });
      {
        final payload = await compute(_encodeBillPayload, <String, Object?>{
          'bill_id': id,
          'expected_version': version,
          'changes': changes,
          if (snapshots != null) 'items': replacement,
          if (extra > 0) 'additional_payment': adjustment,
          if (refundAmount > 0) 'correction_refund': adjustment,
          'reason': note,
          'audit_id': auditId,
        });
        if (utf8.encode(payload).length > 250000) {
          throw const FormatException(
            'Bill correction ki tafseel bohat zyada hai.',
          );
        }
        final operationId = _uuid.v4();
        if (shop.read<String>('connectivity_mode') != 'online_offline') {
          await OperationRecorder.recordOffline(
            _db, d.shopId, d.deviceId, operationId, action, id, payload, now,
          );
        } else {
          await _insert('sync_outbox', {
          'id': operationId,
          'shop_id': d.shopId,
          'operation_type': action,
          'entity_id': id,
          'created_at': now,
          'payload': payload,
          });
        }
      }
    });
  }

  Future<List<BillLine>> _lines(String shop, String billId) async {
    final rows = await _db
        .customSelect(
          '''SELECT id,product_variant_id,product_name,brand_name,size,color,grade,unit_name,
                quantity_milli,sale_rate FROM bill_items
         WHERE shop_id=? AND bill_id=? ORDER BY sort_order,id''',
          variables: [Variable(shop), Variable(billId)],
        )
        .get();
    return rows
        .map(
          (row) => BillLine(
            itemId: row.read<String>('id'),
            product: ProductItem(
              id: row.readNullable<String>('product_variant_id') ?? '',
              name: row.read<String>('product_name'),
              unit: row.read<String>('unit_name'),
              rate: row.read<int>('sale_rate'),
              active: true,
              brand: row.readNullable<String>('brand_name') ?? '',
              size: row.readNullable<String>('size') ?? '',
              color: row.readNullable<String>('color') ?? '',
              grade: row.readNullable<String>('grade') ?? '',
            ),
            quantity: row.read<int>('quantity_milli'),
            rate: row.read<int>('sale_rate'),
          ),
        )
        .toList();
  }

  Future<void> _insert(
    String table,
    Map<String, Object?> row,
  ) => _db.customStatement(
    'INSERT INTO $table (${row.keys.join(',')}) VALUES (${List.filled(row.length, '?').join(',')})',
    row.values.toList(),
  );
}
