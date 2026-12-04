import 'dart:convert';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../activation/data/shop_setup_service.dart';
import '../../subscription/data/license_write_guard.dart';
import '../models/bill.dart';
import '../models/lite_payment.dart';
import '../use_cases/allocate_payment.dart';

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
    Map<String, int> commissions = const {},
  }) async {
    final details = await _setup.details();
    await _guard.requireWrite(shopId: details.shopId);
    final shop = details.shopId;
    final device = details.deviceId;
    final now = DateTime.now().toUtc();
    final timestamp = now.toIso8601String();
    final date = now.add(const Duration(hours: 5)).toIso8601String().substring(0, 10);
    final snapshots = List<BillLine>.of(lines);
    final payments = List<LitePayment>.of(receipts);
    final painterAmounts = Map<String, int>.of(commissions);
    const maxAmount = 99999999999;
    if (snapshots.isEmpty || discount < 0 ||
        snapshots.any((line) => line.quantity <= 0 ||
            line.quantity > 999999999 || line.rate <= 0 ||
            line.rate > maxAmount ~/ 100 ||
            line.product.name.trim().isEmpty || line.product.unit.trim().isEmpty) ||
        painterAmounts.values.any((amount) => amount <= 0 || amount > maxAmount)) {
      throw const FormatException('Bill ki tafseel sahi likhein.');
    }
    final subtotal = await Isolate.run(() {
      var total = 0;
      for (final line in snapshots) {
        total += line.total;
        if (total > 99999999999) {
          throw const FormatException('Bill ki raqam zyada hai.');
        }
      }
      return total;
    });
    if (discount > subtotal) {
      throw const FormatException('Discount bill se zyada nahi ho sakta.');
    }
    final total = subtotal - discount;
    return _db.transaction(() async {
      final actor = await _db.customSelect(
        '''SELECT w.id,w.name,s.next_bill_sequence,d.device_code,
                  sh.connectivity_mode
           FROM local_device_state s
           JOIN shop_devices d ON d.id=s.device_id
           JOIN shops sh ON sh.id=d.shop_id
           JOIN workers w ON w.id=s.last_selected_worker_id AND w.shop_id=d.shop_id
           WHERE d.id=? AND d.shop_id=? AND d.auth_user_id=?
             AND d.status='active' AND sh.status='active' AND w.status='active' ''',
        variables: [Variable(device), Variable(shop), Variable(details.authUserId)],
      ).getSingleOrNull();
      if (actor == null) throw StateError('Worker dobara select karein.');
      final worker = actor.read<String>('id');
      final workerName = actor.read<String>('name');
      final sequence = actor.read<int>('next_bill_sequence');
      final number = '${actor.read<String>('device_code')}-${sequence.toString().padLeft(6, '0')}';
      String? customerName;
      String? customerPhone;
      var previousDue = 0;
      if (customerId != null) {
        final customer = await _db.customSelect(
          '''SELECT name,phone FROM customers
             WHERE shop_id=? AND id=? AND is_active=1''',
          variables: [Variable(shop), Variable(customerId)],
        ).getSingleOrNull();
        if (customer == null) throw StateError('Customer dobara select karein.');
        customerName = customer.read<String>('name');
        customerPhone = customer.read<String>('phone');
        final due = await _db.customSelect(
          '''SELECT
             coalesce((SELECT sum(amount) FROM customer_previous_dues
               WHERE shop_id=?1 AND customer_id=?2 AND status='confirmed'),0)
             + coalesce((SELECT sum(total) FROM bills
               WHERE shop_id=?1 AND customer_id=?2 AND status='confirmed'),0)
             - coalesce((SELECT sum(p.amount) FROM bill_payments p
               JOIN bills b ON b.shop_id=p.shop_id AND b.id=p.bill_id
               WHERE b.shop_id=?1 AND b.customer_id=?2 AND b.status='confirmed'
                 AND p.status='confirmed'),0)
             - coalesce((SELECT sum(amount) FROM customer_payments
               WHERE shop_id=?1 AND customer_id=?2 AND status='confirmed'),0)
             - coalesce((SELECT sum(r.credit_offset) FROM returns r
               JOIN bills b ON b.shop_id=r.shop_id AND b.id=r.bill_id
               WHERE b.shop_id=?1 AND b.customer_id=?2 AND b.status='confirmed'
                 AND r.status='confirmed'),0) AS due''',
          variables: [Variable(shop), Variable(customerId)],
        ).getSingle();
        previousDue = due.read<int>('due');
        if (previousDue < 0) throw StateError('Customer ka baqaya check karein.');
      }
      final allocation = allocatePayment(total: total, previousDue: previousDue,
        registeredCustomer: customerId != null, receipts: payments);
      final billId = _uuid.v4();
      final bill = <String, Object?>{
        'id': billId, 'shop_id': shop, 'worker_id': worker,
        'worker_name': workerName, 'device_id': device,
        'business_date': date, 'bill_number': number,
        'customer_id': customerId, 'customer_name': customerName,
        'customer_phone': customerPhone, 'status': 'confirmed',
        'confirmed_at': timestamp, 'subtotal': subtotal,
        'discount': discount, 'total': total,
        'created_at': timestamp, 'updated_at': timestamp,
      };
      final items = <Map<String, Object?>>[];
      final sale = <Map<String, Object?>>[];
      final recovery = <Map<String, Object?>>[];
      final earned = <Map<String, Object?>>[];
      Map<String, Object?> transactionRow() => {
        'id': _uuid.v4(), 'shop_id': shop, 'device_id': device,
        'business_date': date, 'created_at': timestamp,
        'updated_at': timestamp,
      };
      for (var i = 0; i < snapshots.length; i++) {
        final line = snapshots[i];
        final product = line.product;
        final variant = await _db.customSelect(
          'SELECT id FROM product_variants WHERE shop_id=? AND id=? AND is_active=1',
          variables: [Variable(shop), Variable(product.id)],
        ).getSingleOrNull();
        if (variant == null) throw StateError('Product dobara select karein.');
        items.add({
          'id': _uuid.v4(), 'shop_id': shop, 'bill_id': billId,
          'product_variant_id': product.id, 'product_name': product.name,
          'brand_name': product.brand, 'size': product.size,
          'color': product.color, 'grade': product.grade,
          'unit_name': product.unit, 'quantity_milli': line.quantity,
          'sale_rate': line.rate, 'total_amount': line.total, 'sort_order': i,
          'created_at': timestamp, 'updated_at': timestamp,
        });
      }
      for (final payment in allocation.sale) {
        sale.add({...transactionRow(), 'bill_id': billId,
          'amount': payment.amount, 'payment_method': payment.method.name});
      }
      for (final payment in allocation.recovery) {
        recovery.add({...transactionRow(), 'customer_id': customerId,
          'amount': payment.amount, 'payment_method': payment.method.name,
          'source_bill_id': billId});
      }
      for (final entry in painterAmounts.entries) {
        final painter = await _db.customSelect(
          'SELECT id FROM painters WHERE shop_id=? AND id=? AND is_active=1',
          variables: [Variable(shop), Variable(entry.key)],
        ).getSingleOrNull();
        if (painter == null) throw StateError('Painter dobara select karein.');
        earned.add({...transactionRow(), 'bill_id': billId,
          'painter_id': entry.key, 'amount': entry.value});
      }
      await _insert('bills', bill);
      for (final row in items) { await _insert('bill_items', row); }
      for (final row in sale) { await _insert('bill_payments', row); }
      for (final row in recovery) { await _insert('customer_payments', row); }
      for (final row in earned) { await _insert('painter_commissions', row); }
      await _db.customStatement(
        'UPDATE local_device_state SET next_bill_sequence=? WHERE device_id=?',
        [sequence + 1, device],
      );
      if (actor.read<String>('connectivity_mode') == 'online_offline') {
        final payload = await Isolate.run(() => jsonEncode({
          'bill': bill, 'items': items, 'payments': sale,
          'recoveries': recovery, 'commissions': earned,
        }));
        await _insert('sync_outbox', {
          'id': _uuid.v4(), 'shop_id': shop, 'operation_type': 'confirm_bill',
          'entity_id': billId, 'payload': payload, 'created_at': timestamp,
        });
      }
      return BillSummary(id: billId, number: number, date: date,
        customer: customerName ?? '', total: total, paid: allocation.salePaid,
        confirmedAt: now, customerPhone: customerPhone ?? '',
        previousDue: previousDue, oldRecovery: allocation.recovered);
    });
  }

  Future<void> _insert(String table, Map<String, Object?> row) =>
      _db.customStatement(
        'INSERT INTO $table (${row.keys.join(',')}) VALUES (${List.filled(row.length, '?').join(',')})',
        row.values.toList(),
      );
}
