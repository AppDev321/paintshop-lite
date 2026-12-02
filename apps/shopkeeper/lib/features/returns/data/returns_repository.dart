import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/database_provider.dart';
import '../../../core/database/operation_recorder.dart';
import '../../../core/finance/ledger_repository.dart';
import '../../../core/finance/khata_allocations.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../subscription/data/license_write_guard.dart';
import '../models/return_record.dart';

final returnsRepositoryProvider = Provider<ReturnsRepository>(
  (ref) => ReturnsRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
    ref.watch(licenseWriteGuardProvider),
  ),
);

class ReturnsRepository {
  ReturnsRepository(this.db, this.setup, this.guard);
  final AppDatabase db;
  final ShopSetupService setup;
  final LicenseWriteGuard guard;
  static const _uuid = Uuid();

  Future<List<QueryRow>> _query(String sql, List<String> args) => db
      .customSelect(
        sql,
        variables: args.map((v) => Variable<String>(v)).toList(),
      )
      .get();

  Future<String> _actor(ActivationDetails d) async {
    final rows = await _query(
      '''SELECT w.id FROM local_device_state s JOIN shop_devices d ON d.id=s.device_id
         JOIN workers w ON w.shop_id=d.shop_id AND w.id=s.last_selected_worker_id
         WHERE d.shop_id=? AND d.id=? AND d.auth_user_id=? AND d.status='active' AND w.status='active' ''',
      [d.shopId, d.deviceId, d.authUserId],
    );
    if (rows.length != 1) {
      throw StateError('Worker dobara select karein.');
    }
    return rows.single.read<String>('id');
  }

  Future<String> _system(
    ActivationDetails d,
    String code,
    String type,
    String now,
  ) async {
    final rows = await _query(
      'SELECT id FROM accounts WHERE shop_id=? AND system_code=?',
      [d.shopId, code],
    );
    if (rows.isNotEmpty) {
      return rows.single.read<String>('id');
    }
    final id = _uuid.v4();
    await db.customStatement(
      "INSERT INTO accounts (id,shop_id,name,account_type,account_category,system_code,created_at,updated_at) VALUES (?,?,?,?,'system',?,?,?)",
      [id, d.shopId, code, type, code, now, now],
    );
    return id;
  }

  Future<List<ReturnableItem>> items(String billId) async {
    final d = await setup.details();
    await _actor(d);
    return _items(d, billId);
  }

  Future<List<ReturnableItem>> _items(
    ActivationDetails d,
    String billId,
  ) async {
    final rows = await _query(
      '''SELECT i.id,i.product_name,i.unit_name,i.sale_rate,
         i.quantity_milli-coalesce((SELECT sum(ri.quantity_milli) FROM return_items ri JOIN returns r
           ON r.shop_id=ri.shop_id AND r.id=ri.return_id WHERE ri.shop_id=i.shop_id AND ri.bill_item_id=i.id AND r.status='confirmed'),0) AS remaining,
         i.total_amount-coalesce((SELECT sum(ri.refund_amount) FROM return_items ri JOIN returns r
           ON r.shop_id=ri.shop_id AND r.id=ri.return_id WHERE ri.shop_id=i.shop_id AND ri.bill_item_id=i.id AND r.status='confirmed'),0) AS remaining_amount
         FROM bill_items i JOIN bill_purchases p ON p.shop_id=i.shop_id AND p.id=i.purchase_id
         JOIN bills b ON b.shop_id=p.shop_id AND b.id=p.bill_id
         WHERE b.shop_id=? AND b.id=? AND b.status='confirmed' ORDER BY i.sort_order,i.id''',
      [d.shopId, billId],
    );
    return rows
        .where((r) => r.read<int>('remaining') > 0)
        .map(
          (r) => ReturnableItem(
            r.read<String>('id'),
            r.read<String>('product_name'),
            r.read<String>('unit_name'),
            r.read<int>('remaining'),
            r.read<int>('sale_rate'),
            r.read<int>('remaining_amount'),
          ),
        )
        .toList();
  }

  Future<List<ReturnCommission>> commissions(String billId) async {
    final d = await setup.details();
    await _actor(d);
    return _commissions(d, billId);
  }

  Future<List<ReturnCommission>> _commissions(
    ActivationDetails d,
    String billId,
  ) async {
    final rows = await _query(
      '''SELECT c.id,p.name,c.amount
        -coalesce((SELECT sum(a.amount) FROM painter_payment_allocations a JOIN painter_payments pp ON pp.shop_id=a.shop_id AND pp.id=a.payment_id WHERE a.shop_id=c.shop_id AND a.commission_id=c.id AND pp.status='confirmed'),0)
        -coalesce((SELECT sum(a.amount) FROM return_commission_adjustments a JOIN returns r ON r.shop_id=a.shop_id AND r.id=a.return_id WHERE a.shop_id=c.shop_id AND a.commission_id=c.id AND r.status='confirmed'),0) AS available
        FROM painter_commissions c JOIN bill_painters bp ON bp.shop_id=c.shop_id AND bp.id=c.bill_painter_id
        JOIN painters p ON p.shop_id=bp.shop_id AND p.id=bp.painter_id
        WHERE c.shop_id=? AND bp.bill_id=? AND c.status='confirmed' ''',
      [d.shopId, billId],
    );
    return rows
        .where((r) => r.read<int>('available') > 0)
        .map(
          (r) => ReturnCommission(
            r.read<String>('id'),
            r.read<String>('name'),
            r.read<int>('available'),
          ),
        )
        .toList();
  }

  Future<List<ReturnLine>> receiptItems(String id) async {
    final d = await setup.details();
    await _actor(d);
    final rows = await _query(
      'SELECT * FROM return_items WHERE shop_id=? AND return_id=? ORDER BY created_at,id',
      [d.shopId, id],
    );
    return rows
        .map(
          (r) => ReturnLine(
            r.readNullable<String>('bill_item_id'),
            r.read<String>('product_name'),
            r.read<String>('unit_name'),
            r.read<int>('quantity_milli'),
            r.read<int>('refund_amount'),
            partial: r.read<String>('packing_type') == 'partial',
          ),
        )
        .toList();
  }

  Future<List<ReturnRecord>> list(
    String search, {
    int offset = 0,
    String? id,
    String startDate = '',
    String endDate = '',
  }) async {
    final d = await setup.details();
    await _actor(d);
    final rows = await _query(
      '''SELECT r.*,coalesce(b.bill_number,'') AS number,
        coalesce((SELECT sum(s.amount) FROM return_settlements s WHERE s.shop_id=r.shop_id AND s.return_id=r.id AND s.status='confirmed' AND s.settlement_type IN ('credit_offset','exchange_offset')),0) AS credit,
        coalesce((SELECT sum(s.amount) FROM return_settlements s WHERE s.shop_id=r.shop_id AND s.return_id=r.id AND s.status='confirmed' AND s.settlement_type IN ('cash_refund','account_refund')),0) AS refund
        FROM returns r LEFT JOIN bills b ON b.shop_id=r.shop_id AND b.id=r.bill_id
        WHERE r.shop_id=? AND r.status='confirmed' AND (?='' OR r.id=?)
        AND (instr(lower(coalesce(b.bill_number,'')),?)>0 OR instr(lower(coalesce(r.reason,'')),?)>0 OR instr(r.business_date,?)>0 OR instr(lower('WAP-' || replace(r.business_date,'-','') || '-' || upper(substr(replace(r.id,'-',''),1,6))),?)>0)
        AND (?='' OR r.business_date>=?) AND (?='' OR r.business_date<=?)
        ORDER BY r.business_date DESC,r.created_at DESC,r.id DESC LIMIT 40 OFFSET CAST(? AS INTEGER)''',
      [
        d.shopId,
        id ?? '',
        id ?? '',
        search.toLowerCase(),
        search.toLowerCase(),
        search,
        search.toLowerCase(),
        startDate,
        startDate,
        endDate,
        endDate,
        offset.toString(),
      ],
    );
    return rows.map((r) {
      final total = r.read<int>('total_amount'),
          credit = r.read<int>('credit'),
          refund = r.read<int>('refund');
      return ReturnRecord(
        r.read<String>('id'),
        r.readNullable<String>('bill_id'),
        r.read<String>('number'),
        r.read<String>('business_date'),
        r.readNullable<String>('reason') ?? '',
        total,
        credit,
        refund,
        total - credit - refund,
      );
    }).toList();
  }

  Future<void> save(ReturnInput input) async {
    if (input.lines.isEmpty ||
        input.lines.length > 100 ||
        input.lines.any(
          (l) =>
              l.name.trim().isEmpty ||
              l.unit.trim().isEmpty ||
              l.quantity <= 0 ||
              l.quantity > 999999999 ||
              l.amount < 0 ||
              l.amount > 99999999999,
        ) ||
        (input.billId == null && input.reason.trim().isEmpty)) {
      throw const FormatException('Maal, quantity aur wajah check karein.');
    }
    final total = input.lines.fold<int>(0, (s, l) => s + l.amount);
    if (total > 99999999999 ||
        input.offset < 0 ||
        input.refund < 0 ||
        input.offset + input.refund > total) {
      throw const FormatException(
        'Refund aur adjustment ki raqam check karein.',
      );
    }
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    await db.transaction(() async {
      final actor = await _actor(d);
      final now = DateTime.now().toUtc().toIso8601String(),
          date = businessDate(now);
      final id = _uuid.v4(), op = _uuid.v4();
      String? customer;
      if (input.billId != null) {
        final bill = (await _query(
          "SELECT customer_id FROM bills WHERE shop_id=? AND id=? AND status='confirmed'",
          [d.shopId, input.billId!],
        )).single;
        customer = bill.readNullable<String>('customer_id');
        final available = {
          for (final i in await _items(d, input.billId!)) i.id: i,
        };
        final used = <String>{};
        for (final line in input.lines) {
          final item = available[line.itemId];
          if (item == null ||
              !used.add(item.id) ||
              line.name != item.name ||
              line.unit != item.unit ||
              line.quantity > item.quantity ||
              line.amount > item.remainingAmount ||
              BigInt.from(line.amount) * BigInt.from(1000) >
                  BigInt.from(line.quantity) * BigInt.from(item.rate) +
                      BigInt.from(500)) {
            throw StateError(
              'Wapsi quantity ya raqam available maal se zyada hai.',
            );
          }
        }
        final cap = (await _query(
          '''SELECT coalesce((SELECT sum(total_amount) FROM bill_purchases WHERE shop_id=? AND bill_id=?),0)
            -coalesce((SELECT sum(total_amount) FROM returns WHERE shop_id=? AND bill_id=? AND status='confirmed'),0) AS remaining''',
          [d.shopId, input.billId!, d.shopId, input.billId!],
        )).single.read<int>('remaining');
        if (total > cap) {
          throw StateError('Refund original bill ki baqi raqam se zyada hai.');
        }
      } else if (input.lines.any((l) => l.itemId != null)) {
        throw StateError('Original bill select karein.');
      }
      final pending = total - input.offset - input.refund;
      if (customer == null && (input.offset > 0 || pending > 0)) {
        throw StateError(
          'Udhaar adjustment ya pending refund ke liye registered customer zaroori hai.',
        );
      }
      if (input.offset > 0) {
        final balance = (await _query(
          '''SELECT coalesce(sum(e.debit_amount-e.credit_amount),0) AS due FROM ledger_entries e
            JOIN accounts a ON a.shop_id=e.shop_id AND a.id=e.account_id
            WHERE e.shop_id=? AND e.customer_id=? AND a.system_code='customer_receivable' ''',
          [d.shopId, customer!],
        )).single.read<int>('due');
        if (input.offset > balance) {
          throw StateError('Adjustment customer ke udhaar se zyada hai.');
        }
      }
      await db.customStatement(
        'INSERT INTO returns (id,shop_id,worker_id,device_id,business_date,bill_id,customer_id,reason,total_amount,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        [
          id,
          d.shopId,
          actor,
          d.deviceId,
          date,
          input.billId,
          customer,
          input.reason.trim(),
          total,
          now,
          now,
        ],
      );
      final items = <Map<String, Object?>>[];
      for (final line in input.lines) {
        final itemId = _uuid.v4();
        await db.customStatement(
          'INSERT INTO return_items (id,shop_id,return_id,bill_item_id,product_name,unit_name,quantity_milli,packing_type,refund_amount,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
          [
            itemId,
            d.shopId,
            id,
            line.itemId,
            line.name,
            line.unit,
            line.quantity,
            line.partial ? 'partial' : 'full',
            line.amount,
            now,
            now,
          ],
        );
        items.add({
          'id': itemId,
          'bill_item_id': line.itemId,
          'name': line.name,
          'unit': line.unit,
          'quantity': line.quantity,
          'amount': line.amount,
          'partial': line.partial,
        });
      }
      final postings = <Map<String, Object?>>[];
      final settlements = <Map<String, Object?>>[];
      final returns = await _system(d, 'sales_returns', 'expense', now);
      if (input.offset > 0) {
        final receivable = await _system(
          d,
          'customer_receivable',
          'asset',
          now,
        );
        final payment = _uuid.v4();
        await db.customStatement(
          "INSERT INTO customer_payments (id,shop_id,worker_id,device_id,business_date,customer_id,payment_type,amount,notes,created_at,updated_at) VALUES (?,?,?,?,?,?,'return_offset',?,?,?,?)",
          [
            payment,
            d.shopId,
            actor,
            d.deviceId,
            date,
            customer,
            input.offset,
            'Maal wapsi',
            now,
            now,
          ],
        );
        final allocations = await KhataAllocations(db)
            .customer(d.shopId, customer!, payment, input.offset, now);
        postings.add(
          await LedgerRepository(db).post(
            d,
            actor,
            now,
            op,
            id,
            'return_offset',
            'Maal wapsi adjustment',
            returns,
            receivable,
            input.offset,
            creditCustomerId: customer,
          ),
        );
        settlements.add(
          await _settlement(
            d,
            actor,
            now,
            id,
            customer,
            null,
            'credit_offset',
            input.offset,
          ),
        );
        settlements.add({
          'customer_payment_id': payment,
          'allocations': allocations,
        });
      }
      if (input.refund > 0) {
        final account = await _account(d, input.account);
        postings.add(
          await LedgerRepository(db).post(
            d,
            actor,
            now,
            op,
            id,
            'return_refund',
            'Maal wapsi refund',
            returns,
            account,
            input.refund,
          ),
        );
        settlements.add(
          await _settlement(
            d,
            actor,
            now,
            id,
            customer,
            account,
            'account_refund',
            input.refund,
          ),
        );
      }
      if (pending > 0) {
        final payable = await _system(
          d,
          'customer_refund_payable',
          'liability',
          now,
        );
        postings.add(
          await LedgerRepository(db).post(
            d,
            actor,
            now,
            op,
            id,
            'return_payable',
            'Maal wapsi pending refund',
            returns,
            payable,
            pending,
            creditCustomerId: customer,
          ),
        );
        settlements.add(
          await _settlement(
            d,
            actor,
            now,
            id,
            customer,
            null,
            'payable',
            pending,
          ),
        );
      }
      final adjustments = <Map<String, Object?>>[];
      if (input.commissions.isNotEmpty) {
        if (input.billId == null) {
          throw StateError('Commission ke liye original bill zaroori hai.');
        }
        final available = {
          for (final c in await _commissions(d, input.billId!)) c.id: c,
        };
        for (final entry in input.commissions.entries) {
          if (entry.value == 0) {
            continue;
          }
          final c = available[entry.key];
          if (c == null || entry.value < 0 || entry.value > c.available) {
            throw StateError(
              'Commission adjustment available raqam se zyada hai.',
            );
          }
          final painter = (await _query(
            'SELECT bp.painter_id FROM painter_commissions c JOIN bill_painters bp ON bp.shop_id=c.shop_id AND bp.id=c.bill_painter_id WHERE c.shop_id=? AND c.id=?',
            [d.shopId, c.id],
          )).single.read<String>('painter_id');
          final balance = (await _query(
            "SELECT coalesce(sum(e.credit_amount-e.debit_amount),0) AS due FROM ledger_entries e JOIN accounts a ON a.shop_id=e.shop_id AND a.id=e.account_id WHERE e.shop_id=? AND e.painter_id=? AND a.system_code='painter_payable'",
            [d.shopId, painter],
          )).single.read<int>('due');
          if (entry.value > balance) {
            throw StateError('Painter ka baqi commission kam hai.');
          }
          final adjustment = _uuid.v4();
          await db.customStatement(
            'INSERT INTO return_commission_adjustments (id,shop_id,return_id,commission_id,amount,created_at,updated_at) VALUES (?,?,?,?,?,?,?)',
            [adjustment, d.shopId, id, c.id, entry.value, now, now],
          );
          final payable = await _system(d, 'painter_payable', 'liability', now);
          final expense = await _system(
            d,
            'painter_commission',
            'expense',
            now,
          );
          postings.add(
            await LedgerRepository(db).post(
              d,
              actor,
              now,
              op,
              id,
              'return_commission_adjustment',
              'Maal wapsi commission adjustment',
              payable,
              expense,
              entry.value,
              debitPainterId: painter,
            ),
          );
          adjustments.add({
            'id': adjustment,
            'commission_id': c.id,
            'amount': entry.value,
          });
        }
      }
      await OperationRecorder(db)
          .record(d, actor, now, op, 'create_return', id, {
            'bill_id': input.billId,
            'customer_id': customer,
            'total': total,
            'reason': input.reason,
            'items': items,
            'settlements': settlements,
            'commission_adjustments': adjustments,
            'ledger': postings,
          });
    });
  }

  Future<String> _account(ActivationDetails d, String? account) async {
    if (account == null) {
      throw StateError('Refund account select karein.');
    }
    final rows = await _query(
      "SELECT id FROM accounts WHERE shop_id=? AND id=? AND is_active=1 AND account_category IN ('cash','bank','wallet')",
      [d.shopId, account],
    );
    if (rows.length != 1) {
      throw StateError('Refund account check karein.');
    }
    return account;
  }

  Future<Map<String, Object?>> _settlement(
    ActivationDetails d,
    String actor,
    String now,
    String id,
    String? customer,
    String? account,
    String type,
    int amount,
  ) async {
    final settlement = _uuid.v4();
    await db.customStatement(
      'INSERT INTO return_settlements (id,shop_id,worker_id,device_id,business_date,return_id,account_id,customer_id,settlement_type,amount,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        settlement,
        d.shopId,
        actor,
        d.deviceId,
        businessDate(now),
        id,
        account,
        customer,
        type,
        amount,
        now,
        now,
      ],
    );
    return {
      'id': settlement,
      'account_id': account,
      'customer_id': customer,
      'type': type,
      'amount': amount,
    };
  }

  Future<void> refund(String id, String account, int amount) async {
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    await db.transaction(() async {
      final actor = await _actor(d);
      final row = (await _query(
        '''SELECT r.customer_id,r.total_amount-coalesce((SELECT sum(s.amount) FROM return_settlements s WHERE s.shop_id=r.shop_id AND s.return_id=r.id AND s.status='confirmed' AND s.settlement_type IN ('cash_refund','account_refund','credit_offset','exchange_offset')),0) AS pending
          FROM returns r WHERE r.shop_id=? AND r.id=? AND r.status='confirmed' ''',
        [d.shopId, id],
      )).single;
      if (amount <= 0 || amount > row.read<int>('pending')) {
        throw StateError('Pending refund ki raqam check karein.');
      }
      final customer = row.read<String>('customer_id');
      final cash = await _account(d, account);
      final now = DateTime.now().toUtc().toIso8601String(), op = _uuid.v4();
      final payable = await _system(
        d,
        'customer_refund_payable',
        'liability',
        now,
      );
      final settlement = await _settlement(
        d,
        actor,
        now,
        id,
        customer,
        cash,
        'account_refund',
        amount,
      );
      final ledger = await LedgerRepository(db).post(
        d,
        actor,
        now,
        op,
        id,
        'return_refund_payment',
        'Pending refund payment',
        payable,
        cash,
        amount,
        debitCustomerId: customer,
      );
      await OperationRecorder(db).record(
        d,
        actor,
        now,
        op,
        'refund_return',
        id,
        {'settlement': settlement, 'ledger': ledger},
      );
    });
  }

  Future<void> exchange(String id, String billId, int amount) async {
    if (amount <= 0) {
      throw const FormatException('Sahi raqam likhein.');
    }
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    await db.transaction(() async {
      final actor = await _actor(d);
      final now = DateTime.now().toUtc().toIso8601String(), op = _uuid.v4();
      final ret = (await _query(
        """SELECT r.customer_id,r.bill_id,r.exchange_bill_id,r.total_amount-coalesce((SELECT sum(s.amount) FROM return_settlements s WHERE s.shop_id=r.shop_id AND s.return_id=r.id AND s.status='confirmed' AND s.settlement_type IN ('cash_refund','account_refund','credit_offset','exchange_offset')),0) AS pending
        FROM returns r WHERE r.shop_id=? AND r.id=? AND r.status='confirmed'""",
        [d.shopId, id],
      )).single;
      final customer = ret.readNullable<String>('customer_id');
      final linked = ret.readNullable<String>('exchange_bill_id');
      if (customer == null ||
          billId == ret.readNullable<String>('bill_id') ||
          (linked != null && linked != billId) ||
          amount > ret.read<int>('pending')) {
        throw StateError(
          'Exchange ke liye same customer ka doosra unpaid bill select karein.',
        );
      }
      final purchase = (await _query(
        """SELECT p.id,p.total_amount-coalesce((SELECT sum(bp.amount) FROM bill_payments bp WHERE bp.shop_id=b.shop_id AND bp.bill_id=b.id AND bp.status='confirmed'),0)
         -coalesce((SELECT sum(a.amount) FROM customer_payment_allocations a JOIN customer_payments cp ON cp.shop_id=a.shop_id AND cp.id=a.payment_id WHERE a.shop_id=p.shop_id AND a.purchase_id=p.id AND cp.status='confirmed'),0) AS due
         FROM bill_purchases p JOIN bills b ON b.shop_id=p.shop_id AND b.id=p.bill_id
         WHERE b.shop_id=? AND b.id=? AND b.customer_id=? AND b.status='confirmed'""",
        [d.shopId, billId, customer],
      )).single;
      if (amount > purchase.read<int>('due')) {
        throw StateError('Exchange raqam naye bill ke baqi se zyada hai.');
      }
      final payment = _uuid.v4(), allocation = _uuid.v4();
      await db.customStatement(
        "INSERT INTO customer_payments (id,shop_id,worker_id,device_id,business_date,customer_id,payment_type,amount,notes,created_at,updated_at) VALUES (?,?,?,?,?,?,'return_offset',?,?,?,?)",
        [
          payment,
          d.shopId,
          actor,
          d.deviceId,
          businessDate(now),
          customer,
          amount,
          'Maal exchange',
          now,
          now,
        ],
      );
      await db.customStatement(
        'INSERT INTO customer_payment_allocations (id,shop_id,payment_id,purchase_id,amount,created_at,updated_at) VALUES (?,?,?,?,?,?,?)',
        [
          allocation,
          d.shopId,
          payment,
          purchase.read<String>('id'),
          amount,
          now,
          now,
        ],
      );
      final payable = await _system(
        d,
        'customer_refund_payable',
        'liability',
        now,
      );
      final receivable = await _system(d, 'customer_receivable', 'asset', now);
      final ledger = await LedgerRepository(db).post(
        d,
        actor,
        now,
        op,
        id,
        'return_exchange',
        'Maal exchange',
        payable,
        receivable,
        amount,
        debitCustomerId: customer,
        creditCustomerId: customer,
      );
      final settlement = await _settlement(
        d,
        actor,
        now,
        id,
        customer,
        null,
        'exchange_offset',
        amount,
      );
      await db.customStatement(
        'UPDATE returns SET exchange_bill_id=?,updated_at=?,version=version+1 WHERE shop_id=? AND id=?',
        [billId, now, d.shopId, id],
      );
      await OperationRecorder(db)
          .record(d, actor, now, op, 'exchange_return', id, {
            'bill_id': billId,
            'payment_id': payment,
            'allocation_id': allocation,
            'settlement': settlement,
            'ledger': ledger,
          });
    });
  }
}
