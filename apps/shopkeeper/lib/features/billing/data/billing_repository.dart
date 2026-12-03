import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/database_provider.dart';
import '../../../core/database/operation_recorder.dart';
import '../../../core/finance/ledger_repository.dart';
import '../../../core/finance/account_balances.dart';
import '../../../core/finance/khata_allocations.dart';
import '../../accounts/data/accounts_service.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../subscription/data/license_write_guard.dart';
import '../models/bill.dart';
import '../../products/models/product_item.dart';

final billingRepositoryProvider = Provider<BillingRepository>((ref) {
  return BillingRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
    ref.watch(licenseWriteGuardProvider),
    ref.watch(accountsServiceProvider),
  );
});

class BillingRepository {
  BillingRepository(this._db, this._setup, this._guard, this._accounts)
    : _ledger = LedgerRepository(_db),
      _recorder = OperationRecorder(_db);

  final AppDatabase _db;
  final ShopSetupService _setup;
  final LicenseWriteGuard _guard;
  final AccountsService _accounts;
  final LedgerRepository _ledger;
  final OperationRecorder _recorder;
  static const _uuid = Uuid();
  static const int _maxSafeInteger = 9007199254740991;

  Future<List<QueryRow>> _query(String sql, List<String> args) => _db
      .customSelect(
        sql,
        variables: args.map((value) => Variable<String>(value)).toList(),
      )
      .get();

  Future<QueryRow> _actor(ActivationDetails d) async {
    final rows = await _query(
      '''SELECT w.id, s.next_bill_sequence FROM local_device_state s
         JOIN shop_devices d ON d.id = s.device_id
         JOIN workers w ON w.shop_id = d.shop_id
           AND w.id = s.last_selected_worker_id
         WHERE d.id = ? AND d.shop_id = ? AND d.auth_user_id = ?
           AND d.status = 'active' AND w.status = 'active' ''',
      [d.deviceId, d.shopId, d.authUserId],
    );
    if (rows.length != 1) {
      throw StateError('Worker dobara select karein.');
    }
    return rows.single;
  }

  Future<List<BillAccount>> _missing(ActivationDetails d, String date) async {
    final rows = await _query(
      '''SELECT a.id, CASE WHEN a.account_category='cash' AND w.role='owner' THEN 'Cash in Hand' ELSE a.name END AS name,
         coalesce((SELECT sum(l.debit_amount-l.credit_amount) FROM ledger_entries l WHERE l.shop_id=a.shop_id AND l.account_id=a.id),0) AS balance FROM accounts a
         LEFT JOIN workers w ON w.shop_id = a.shop_id AND w.id = a.worker_id
         WHERE a.shop_id = ? AND a.is_active = 1
           AND (a.account_category IN ('bank','wallet')
             OR (a.account_category = 'cash' AND w.role = 'owner'))
           AND NOT EXISTS (SELECT 1 FROM daily_openings o
             WHERE o.shop_id = a.shop_id AND o.account_id = a.id
               AND o.business_date = ?)
         ORDER BY a.name''',
      [d.shopId, date],
    );
    final previousDate = DateTime.parse(date)
        .subtract(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);
    final balances = await AccountBalances(_db)
        .period(d.shopId, previousDate, previousDate);
    final previous = {
      for (final row in balances)
        row.read<String>('id'): row.read<int>('closing'),
    };
    return rows
        .map(
          (row) => BillAccount(
            row.read<String>('id'),
            row.read<String>('name'),
            false,
            openingBalance: previous[row.read<String>('id')] ?? 0,
          ),
        )
        .toList();
  }

  Future<BillPaymentOptions> options() async {
    await _accounts.ensureCashAccounts();
    final d = await _setup.details();
    final actor = await _actor(d);
    final rows = await _query(
      '''SELECT a.id, CASE WHEN a.account_category='cash' AND w.role='owner' THEN 'Cash in Hand' ELSE a.name END AS name, a.worker_id, a.account_category FROM accounts a
         LEFT JOIN workers w ON w.shop_id=a.shop_id AND w.id=a.worker_id
         WHERE a.shop_id = ? AND a.is_active = 1
           AND a.account_category IN ('cash','bank','wallet')
         ORDER BY name''',
      [d.shopId],
    );
    final accounts = rows
        .map(
          (row) => BillAccount(
            row.read<String>('id'),
            row.read<String>('name'),
            row.read<String>('account_category') == 'cash' &&
                row.readNullable<String>('worker_id') ==
                    actor.read<String>('id'),
          ),
        )
        .toList();
    return BillPaymentOptions(
      accounts,
      await _missing(d, businessDate(DateTime.now().toUtc().toIso8601String())),
    );
  }

  Future<List<BillPainter>> painters(String search) async {
    final d = await _setup.details();
    await _actor(d);
    final term = search.trim().toLowerCase();
    final rows = await _query(
      '''SELECT id,name,phone FROM painters WHERE shop_id=? AND is_active=1
         AND (instr(lower(name),?)>0 OR instr(coalesce(phone,''),?)>0 OR ?='')
         ORDER BY name COLLATE NOCASE,id LIMIT 50''',
      [d.shopId, term, term, term],
    );
    return rows
        .map(
          (r) => BillPainter(
            r.read<String>('id'),
            r.read<String>('name'),
            r.readNullable<String>('phone') ?? '',
          ),
        )
        .toList();
  }

  Future<String> _resolvePainter(
    ActivationDetails d,
    PainterCommissionInput input,
    String now,
  ) async {
    if (input.painterId != null) {
      final rows = await _query(
        'SELECT id FROM painters WHERE shop_id=? AND id=? AND is_active=1',
        [d.shopId, input.painterId!],
      );
      if (rows.length != 1) {
        throw StateError('Painter dobara select karein.');
      }
      return rows.single.read<String>('id');
    }
    final name = input.name.trim();
    var phone = input.phone.trim().replaceAll(RegExp(r'[\s-]'), '');
    if (phone.startsWith('+92')) {
      phone = '0${phone.substring(3)}';
    }
    if (name.isEmpty ||
        (phone.isNotEmpty && !RegExp(r'^03\d{9}$').hasMatch(phone))) {
      throw const FormatException('Painter ka naam aur mobile sahi likhein.');
    }
    final rows = await _query(
      '''SELECT id,name,is_active FROM painters WHERE shop_id=? AND
         ((?<>'' AND phone=?) OR (?='' AND lower(trim(name))=lower(?) AND coalesce(phone,'')=''))''',
      [d.shopId, phone, phone, phone, name],
    );
    if (rows.isNotEmpty) {
      if (rows.length != 1 ||
          rows.single.read<int>('is_active') != 1 ||
          rows.single.read<String>('name').trim().toLowerCase() !=
              name.toLowerCase()) {
        throw StateError('Painter ka existing record check karein.');
      }
      return rows.single.read<String>('id');
    }
    final id = _uuid.v4();
    await _db.customStatement(
      'INSERT INTO painters (id,shop_id,name,phone,created_at,updated_at) VALUES (?,?,?,?,?,?)',
      [id, d.shopId, name, phone.isEmpty ? null : phone, now, now],
    );
    return id;
  }

  Future<List<BillAccount>> openingAccounts({bool edit = false}) async {
    await _accounts.ensureCashAccounts();
    final d = await _setup.details();
    await _actor(d);
    final date = businessDate(DateTime.now().toUtc().toIso8601String());
    if (!edit) return _missing(d, date);
    final rows = await _query(
      '''SELECT a.id, CASE WHEN a.account_category='cash' THEN 'Cash in Hand' ELSE a.name END AS name,
         o.actual_amount, o.version,
         coalesce((SELECT sum(l.debit_amount-l.credit_amount)
           FROM ledger_entries l JOIN financial_transactions t
           ON t.shop_id=l.shop_id AND t.id=l.transaction_id
           WHERE l.shop_id=a.shop_id AND l.account_id=a.id
           AND t.business_date<?),0) AS previous
         FROM daily_openings o JOIN accounts a ON a.shop_id=o.shop_id AND a.id=o.account_id
         WHERE o.shop_id=? AND o.business_date=? AND a.is_active=1
         ORDER BY a.account_category='cash' DESC,a.name''',
      [date, d.shopId, date],
    );
    final previousDate = DateTime.parse(date)
        .subtract(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);
    final balances = await AccountBalances(_db)
        .period(d.shopId, previousDate, previousDate);
    final previous = {
      for (final row in balances)
        row.read<String>('id'): row.read<int>('closing'),
    };
    return rows
        .map(
          (r) => BillAccount(
            r.read<String>('id'),
            r.read<String>('name'),
            false,
            openingBalance: previous[r.read<String>('id')] ?? 0,
            savedOpening: r.read<int>('actual_amount'),
            openingVersion: r.read<int>('version'),
          ),
        )
        .toList();
  }

  Future<int> workerOpeningBalance() async {
    final d = await _setup.details();
    await _actor(d);
    final rows = await _query(
      '''SELECT coalesce(sum(l.debit_amount-l.credit_amount),0) AS balance
         FROM ledger_entries l JOIN accounts a ON a.shop_id=l.shop_id AND a.id=l.account_id
         JOIN workers w ON w.shop_id=a.shop_id AND w.id=a.worker_id
         JOIN financial_transactions t ON t.shop_id=l.shop_id AND t.id=l.transaction_id
         WHERE l.shop_id=? AND a.account_category='cash' AND w.role<>'owner' AND t.business_date<? ''',
      [d.shopId, businessDate(DateTime.now().toUtc().toIso8601String())],
    );
    return rows.single.read<int>('balance');
  }

  Future<void> openDay(
    Map<String, int> amounts, {
    int contribution = 0,
    String reason = '',
    Map<String, int> versions = const {},
  }) async {
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    if (amounts.values.any((v) => v < 0 || v > 99999999999)) {
      throw const FormatException('Opening balance sahi likhein.');
    }
    await _db.transaction(() async {
      final actor = (await _actor(d)).read<String>('id');
      final now = DateTime.now().toUtc().toIso8601String();
      final date = businessDate(now);
      final missing = await _missing(d, date);
      if (versions.isEmpty && missing.any((a) => !amounts.containsKey(a.id))) {
        throw StateError('Tamam accounts ki opening darj karein.');
      }
      if (contribution > 0) {
        final cash = missing.where((a) => a.name == 'Cash in Hand').toList();
        if (cash.length != 1) throw StateError('Cash opening check karein.');
        await _accounts.ownerFunds(
          cash.single.id,
          'contribution',
          contribution,
          'Subah shop mein raqam dali',
          allowNegative: true,
        );
      }
      for (final entry in amounts.entries) {
        final existing = await _query(
          'SELECT id,actual_amount,version,created_at FROM daily_openings WHERE shop_id=? AND account_id=? AND business_date=?',
          [d.shopId, entry.key, date],
        );
        if (existing.isNotEmpty && !versions.containsKey(entry.key)) continue;
        if (existing.isEmpty && !missing.any((a) => a.id == entry.key)) {
          throw StateError('Account dobara select karein.');
        }
        if (versions.containsKey(entry.key) &&
            (existing.isEmpty ||
                existing.single.read<int>('version') != versions[entry.key])) {
          throw StateError('Opening badal gayi hai. Dobara kholein.');
        }
        final old = existing.firstOrNull;
        final id = old?.read<String>('id') ?? _uuid.v4();
        final recorded = (await _query(
          '''SELECT coalesce(sum(l.debit_amount-l.credit_amount),0) AS balance
             FROM ledger_entries l JOIN financial_transactions t
             ON t.shop_id=l.shop_id AND t.id=l.transaction_id
             WHERE l.shop_id=? AND l.account_id=?
             AND (t.business_date<? OR (t.business_date=? AND
               (t.created_at<=? OR t.transaction_type='daily_opening_reconcile')))''',
          [
            d.shopId,
            entry.key,
            date,
            date,
            old?.read<String>('created_at') ?? now,
          ],
        )).single.read<int>('balance');
        final delta = entry.value - recorded;
        final op = _uuid.v4();
        final ledger = <Map<String, Object?>>[];
        if (delta != 0) {
          final equity = await _system(d, 'adjustment', 'equity', now);
          ledger.add(
            await _ledger.post(
              d,
              actor,
              now,
              op,
              id,
              'daily_opening_reconcile',
              'Opening raqam ka farq',
              delta > 0 ? entry.key : equity,
              delta > 0 ? equity : entry.key,
              delta.abs(),
              date: date,
            ),
          );
        }
        if (old == null) {
          await _db.customStatement(
            '''INSERT INTO daily_openings
               (id,shop_id,worker_id,device_id,business_date,account_id,actual_amount,notes,created_at,updated_at)
               VALUES (?,?,?,?,?,?,?,?,?,?)''',
            [
              id,
              d.shopId,
              actor,
              d.deviceId,
              date,
              entry.key,
              entry.value,
              reason.trim(),
              now,
              now,
            ],
          );
        } else {
          await _db.customStatement(
            'UPDATE daily_openings SET actual_amount=?,notes=?,updated_at=?,version=version+1 WHERE shop_id=? AND id=?',
            [entry.value, reason.trim(), now, d.shopId, id],
          );
        }
        await _recorder.record(
          d,
          actor,
          now,
          op,
          'daily_opening',
          id,
          {
            'business_date': date,
            'openings': [
              {
                'id': id,
                'account_id': entry.key,
                'actual_amount': entry.value,
                'version': (old?.read<int>('version') ?? 0) + 1,
              },
            ],
            'ledger': ledger,
            'reason': reason.trim(),
          },
          before: old == null
              ? null
              : {'actual_amount': old.read<int>('actual_amount')},
          reason: reason.trim().isEmpty ? null : reason.trim(),
        );
      }
    });
  }

  Future<String> _system(
    ActivationDetails d,
    String code,
    String type,
    String now,
  ) async {
    final rows = await _query(
      'SELECT id FROM accounts WHERE shop_id = ? AND system_code = ?',
      [d.shopId, code],
    );
    if (rows.isNotEmpty) {
      return rows.single.read<String>('id');
    }
    final id = _uuid.v4();
    await _db.customStatement(
      '''INSERT INTO accounts
         (id,shop_id,name,account_type,account_category,system_code,created_at,updated_at)
         VALUES (?,?,?,?,'system',?,?,?)''',
      [id, d.shopId, code, type, code, now, now],
    );
    return id;
  }

  Future<String?> _customer(
    ActivationDetails d,
    BillPaymentInput input,
    String now,
  ) async {
    if (input.customerId != null) {
      final rows = await _query(
        'SELECT id FROM customers WHERE shop_id=? AND id=? AND is_active=1',
        [d.shopId, input.customerId!],
      );
      if (rows.length != 1) {
        throw StateError('Customer dobara select karein.');
      }
      return rows.single.read<String>('id');
    }
    final name = input.customerName.trim();
    var phone = input.customerPhone.trim().replaceAll(RegExp(r'[\s-]'), '');
    if (phone.startsWith('+92')) {
      phone = '0${phone.substring(3)}';
    }
    if (name.isEmpty && phone.isEmpty) {
      return null;
    }
    if (phone.isEmpty) {
      return null;
    }
    if (!RegExp(r'^03\d{9}$').hasMatch(phone) || name.isEmpty) {
      throw const FormatException('Customer ka naam aur mobile sahi likhein.');
    }
    final rows = await _query(
      '''SELECT id,name,is_active FROM customers
         WHERE shop_id = ? AND (phone = ? OR phone = ?)''',
      [d.shopId, phone, '+92${phone.substring(1)}'],
    );
    if (rows.isNotEmpty) {
      if (rows.length != 1 ||
          rows.single.read<int>('is_active') != 1 ||
          rows.single.read<String>('name').trim().toLowerCase() !=
              name.toLowerCase()) {
        throw StateError('Is mobile ka customer record check karein.');
      }
      return rows.single.read<String>('id');
    }
    final id = _uuid.v4();
    await _db.customStatement(
      '''INSERT INTO customers (id,shop_id,name,phone,created_at,updated_at)
         VALUES (?,?,?,?,?,?)''',
      [id, d.shopId, name, phone, now, now],
    );
    return id;
  }

  Future<BillSummary> save(
    List<BillLine> lines,
    BillPaymentInput input, {
    String? heldId,
  }) async {
    if (lines.isEmpty ||
        lines.length > 500 ||
        lines.any(
          (line) =>
              line.quantity <= 0 ||
              line.quantity > 999999999 ||
              line.rate <= 0 ||
              line.rate > 99999999999 ||
              line.product.name.trim().isEmpty ||
              line.product.unit.trim().isEmpty ||
              line.quantity > _maxSafeInteger ~/ line.rate,
        )) {
      throw const FormatException('Maal ki quantity aur rate sahi likhein.');
    }
    var subtotal = 0;
    for (final line in lines) {
      subtotal += line.total;
      if (subtotal > 99999999999) {
        throw const FormatException('Bill ki raqam zyada hai.');
      }
    }
    final total = subtotal - input.discount;
    final payments = input.payments;
    if (input.commissions.length > 20 ||
        input.commissions.any((c) => c.amount < 0 || c.amount > 99999999999)) {
      throw const FormatException('Painter commission sahi likhein.');
    }
    if (subtotal > 99999999999 ||
        input.discount < 0 ||
        total <= 0 ||
        input.paid < 0 ||
        input.previousDue < 0 ||
        input.previousDue > 99999999999 ||
        input.advanceUsed < 0 ||
        input.advanceUsed > total ||
        input.paid > total - input.advanceUsed + input.previousDue ||
        input.primaryAmount < 0 ||
        (input.primaryAmount > 0 && input.accountId == null) ||
        payments.length > 20 ||
        payments.any(
          (p) => p.amount <= 0 || p.amount > total + input.previousDue,
        ) ||
        payments.map((p) => p.accountId).toSet().length != payments.length ||
        payments.fold<int>(0, (sum, p) => sum + p.amount) != input.paid) {
      throw const FormatException('Bill aur payment ki raqam sahi likhein.');
    }
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    return _db.transaction(() async {
      final actorRow = await _actor(d);
      final actor = actorRow.read<String>('id');
      final now = DateTime.now().toUtc().toIso8601String();
      final date = businessDate(now);
      if ((await _missing(d, date)).isNotEmpty) {
        throw StateError('Pehle aaj ka opening balance likhein.');
      }
      for (final payment in payments) {
        final accounts = await _query(
          '''SELECT id FROM accounts WHERE shop_id = ? AND id = ?
             AND is_active = 1 AND account_category IN ('cash','bank','wallet')''',
          [d.shopId, payment.accountId],
        );
        if (accounts.length != 1) {
          throw StateError('Sahi payment account select karein.');
        }
      }
      final customer = await _customer(d, input, now);
      final billPaid = input.paid < total - input.advanceUsed
          ? input.paid
          : total - input.advanceUsed;
      final recovery = input.paid - billPaid;
      if ((billPaid < total || recovery > 0 || input.advanceUsed > 0) &&
          customer == null) {
        throw const FormatException(
          'Udhaar ke liye customer naam aur mobile zaroori hain.',
        );
      }
      int? previousDue;
      if (customer != null) {
        final balances = (await _query(
          '''SELECT coalesce(sum(CASE WHEN a.system_code='customer_receivable'
             THEN e.debit_amount-e.credit_amount ELSE 0 END),0) AS due,
             coalesce(sum(CASE WHEN a.system_code='customer_advance'
             THEN e.credit_amount-e.debit_amount ELSE 0 END),0) AS advance
             FROM ledger_entries e JOIN accounts a ON a.shop_id=e.shop_id AND a.id=e.account_id
             WHERE e.shop_id=? AND e.customer_id=?''',
          [d.shopId, customer],
        )).single;
        previousDue = balances.read<int>('due');
        if (recovery > balances.read<int>('due') ||
            input.advanceUsed > balances.read<int>('advance')) {
          throw StateError(
            'Customer ka balance badal gaya hai. Payment dobara check karein.',
          );
        }
      }
      final salePayments = <BillPaymentPart>[];
      final recoveries = <BillPaymentPart>[];
      var remaining = billPaid;
      for (final payment in payments) {
        final applied = payment.amount < remaining ? payment.amount : remaining;
        if (applied > 0) {
          salePayments.add(BillPaymentPart(payment.accountId, applied));
        }
        if (payment.amount > applied) {
          recoveries.add(
            BillPaymentPart(payment.accountId, payment.amount - applied),
          );
        }
        remaining -= applied;
      }
      final sequence = actorRow.read<int>('next_bill_sequence');
      final number = '${d.deviceCode}-${sequence.toString().padLeft(6, '0')}';
      final id = heldId ?? _uuid.v4();
      final purchase = _uuid.v4();
      final op = _uuid.v4();
      if (heldId != null) {
        await _clearHeld(d, heldId);
      }
      if (heldId == null) {
        await _db.customStatement(
          '''INSERT INTO bills
             (id,shop_id,worker_id,device_id,business_date,bill_number,
              customer_id,customer_name,customer_phone,status,confirmed_at,created_at,updated_at)
             VALUES (?,?,?,?,?,?,?,?,?,'confirmed',?,?,?)''',
          [
            id,
            d.shopId,
            actor,
            d.deviceId,
            date,
            number,
            customer,
            input.customerName.trim(),
            input.customerPhone.trim(),
            now,
            now,
            now,
          ],
        );
      } else {
        await _db.customStatement(
          '''UPDATE bills SET worker_id=?,device_id=?,business_date=?,bill_number=?,
             customer_id=?,customer_name=?,customer_phone=?,status='confirmed',
             confirmed_at=?,updated_at=?,version=version+1
             WHERE shop_id=? AND id=? AND status='held' ''',
          [
            actor,
            d.deviceId,
            date,
            number,
            customer,
            input.customerName.trim(),
            input.customerPhone.trim(),
            now,
            now,
            d.shopId,
            id,
          ],
        );
      }
      await _db.customStatement(
        '''INSERT INTO bill_purchases
           (id,shop_id,bill_id,worker_id,device_id,business_date,subtotal,
            discount_type,discount_value,discount_amount,total_amount,created_at,updated_at)
           VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)''',
        [
          purchase,
          d.shopId,
          id,
          actor,
          d.deviceId,
          date,
          subtotal,
          input.discount == 0 ? 'none' : 'fixed',
          input.discount,
          input.discount,
          total,
          now,
          now,
        ],
      );
      final items = <Map<String, Object?>>[];
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final p = line.product;
        final variant = p.id.isEmpty ? null : p.id;
        if (variant != null) {
          final matches = await _query(
            '''SELECT v.id FROM product_variants v JOIN products p
               ON p.shop_id = v.shop_id AND p.id = v.product_id
               WHERE v.shop_id = ? AND v.id = ? AND v.is_active = 1 AND p.is_active = 1''',
            [d.shopId, variant],
          );
          if (matches.length != 1) {
            throw StateError('Maal dobara select karein.');
          }
        }
        final item = _uuid.v4();
        await _db.customStatement(
          '''INSERT INTO bill_items
             (id,shop_id,purchase_id,product_variant_id,product_name,brand_name,
              size,color,grade,unit_name,quantity_milli,sale_rate,total_amount,
              sort_order,created_at,updated_at)
             VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)''',
          [
            item,
            d.shopId,
            purchase,
            variant,
            p.name,
            p.brand,
            p.size,
            p.color,
            p.grade,
            p.unit,
            line.quantity,
            line.rate,
            line.total,
            i,
            now,
            now,
          ],
        );
        items.add({
          'id': item,
          'product_variant_id': variant,
          'product_name': p.name,
          'brand_name': p.brand,
          'size': p.size,
          'color': p.color,
          'grade': p.grade,
          'unit_name': p.unit,
          'quantity_milli': line.quantity,
          'sale_rate': line.rate,
          'total_amount': line.total,
        });
      }
      final sales = await _system(d, 'sales', 'income', now);
      final postings = <Map<String, Object?>>[];
      // Credit sales and cash receipts remain distinguishable.
      if (customer != null) {
        final receivable = await _system(
          d,
          'customer_receivable',
          'asset',
          now,
        );
        postings.add(
          await _ledger.post(
            d,
            actor,
            now,
            op,
            id,
            'bill_sale',
            'Bill $number',
            receivable,
            sales,
            total,
            debitCustomerId: customer,
          ),
        );
        for (final payment in salePayments) {
          postings.add(
            await _ledger.post(
              d,
              actor,
              now,
              op,
              id,
              'bill_payment',
              'Bill $number payment',
              payment.accountId,
              receivable,
              payment.amount,
              creditCustomerId: customer,
            ),
          );
        }
      } else {
        for (final payment in salePayments) {
          postings.add(
            await _ledger.post(
              d,
              actor,
              now,
              op,
              id,
              'bill_sale',
              'Bill $number',
              payment.accountId,
              sales,
              payment.amount,
            ),
          );
        }
      }
      final paymentRecords = <Map<String, Object?>>[];
      for (final payment in salePayments) {
        final paymentId = _uuid.v4();
        await _db.customStatement(
          '''INSERT INTO bill_payments
             (id,shop_id,worker_id,device_id,business_date,bill_id,account_id,
              amount,verified_at,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)''',
          [
            paymentId,
            d.shopId,
            actor,
            d.deviceId,
            date,
            id,
            payment.accountId,
            payment.amount,
            now,
            now,
            now,
          ],
        );
        paymentRecords.add({
          'id': paymentId,
          'account_id': payment.accountId,
          'amount': payment.amount,
          'status': 'confirmed',
        });
      }
      final recoveryRecords = <Map<String, Object?>>[];
      for (final payment in recoveries) {
        final receivable = await _system(
          d,
          'customer_receivable',
          'asset',
          now,
        );
        final recoveryId = _uuid.v4();
        await _db.customStatement(
          '''INSERT INTO customer_payments
             (id,shop_id,worker_id,device_id,business_date,customer_id,account_id,payment_type,
              amount,notes,verified_at,created_at,updated_at)
             VALUES (?,?,?,?,?,?,?,'recovery',?,?,?,?,?)''',
          [
            recoveryId,
            d.shopId,
            actor,
            d.deviceId,
            date,
            customer,
            payment.accountId,
            payment.amount,
            'Purana udhaar with bill $number',
            now,
            now,
            now,
          ],
        );
        postings.add(
          await _ledger.post(
            d,
            actor,
            now,
            op,
            recoveryId,
            'customer_recovery',
            'Purana udhaar — $number',
            payment.accountId,
            receivable,
            payment.amount,
            creditCustomerId: customer,
          ),
        );
        final allocations = await KhataAllocations(_db)
            .customer(d.shopId, customer!, recoveryId, payment.amount, now);
        recoveryRecords.add({
          'allocations': allocations,
          'id': recoveryId,
          'customer_id': customer,
          'account_id': payment.accountId,
          'amount': payment.amount,
        });
      }
      if (input.advanceUsed > 0) {
        final advance = await _system(d, 'customer_advance', 'liability', now);
        final receivable = await _system(
          d,
          'customer_receivable',
          'asset',
          now,
        );
        final offsetId = _uuid.v4();
        await _db.customStatement(
          '''INSERT INTO customer_payments (id,shop_id,worker_id,device_id,business_date,customer_id,payment_type,amount,notes,created_at,updated_at)
             VALUES (?,?,?,?,?,?,'advance_offset',?,?,?,?)''',
          [
            offsetId,
            d.shopId,
            actor,
            d.deviceId,
            date,
            customer,
            input.advanceUsed,
            'Advance used on $number',
            now,
            now,
          ],
        );
        await _db.customStatement(
          '''INSERT INTO customer_payment_allocations (id,shop_id,payment_id,purchase_id,amount,created_at,updated_at)
             VALUES (?,?,?,?,?,?,?)''',
          [
            _uuid.v4(),
            d.shopId,
            offsetId,
            purchase,
            input.advanceUsed,
            now,
            now,
          ],
        );
        postings.add(
          await _ledger.post(
            d,
            actor,
            now,
            op,
            offsetId,
            'customer_advance_offset',
            'Advance — $number',
            advance,
            receivable,
            input.advanceUsed,
            debitCustomerId: customer,
            creditCustomerId: customer,
          ),
        );
        recoveryRecords.add({
          'id': offsetId,
          'customer_id': customer,
          'purchase_id': purchase,
          'amount': input.advanceUsed,
          'payment_type': 'advance_offset',
        });
      }
      final commissionRecords = <Map<String, Object?>>[];
      final painterIds = <String>{};
      for (final commission in input.commissions) {
        final painter = await _resolvePainter(d, commission, now);
        if (!painterIds.add(painter)) {
          throw StateError('Ek painter dobara add nahi ho sakta.');
        }
        final link = _uuid.v4();
        final commissionId = _uuid.v4();
        await _db.customStatement(
          '''INSERT INTO bill_painters (id,shop_id,bill_id,painter_id,created_at,updated_at)
             VALUES (?,?,?,?,?,?)''',
          [link, d.shopId, id, painter, now, now],
        );
        await _db.customStatement(
          '''INSERT INTO painter_commissions
             (id,shop_id,worker_id,device_id,business_date,bill_painter_id,purchase_id,amount,created_at,updated_at)
             VALUES (?,?,?,?,?,?,?,?,?,?)''',
          [
            commissionId,
            d.shopId,
            actor,
            d.deviceId,
            date,
            link,
            purchase,
            commission.amount,
            now,
            now,
          ],
        );
        if (commission.amount > 0) {
          final expense = await _system(
            d,
            'painter_commission',
            'expense',
            now,
          );
          final payable = await _system(d, 'painter_payable', 'liability', now);
          postings.add(
            await _ledger.post(
              d,
              actor,
              now,
              op,
              id,
              'painter_commission',
              'Bill $number commission',
              expense,
              payable,
              commission.amount,
              creditPainterId: painter,
            ),
          );
        }
        commissionRecords.add({
          'id': commissionId,
          'bill_painter_id': link,
          'painter_id': painter,
          'name': commission.name,
          'phone': commission.phone,
          'amount': commission.amount,
          'purchase_id': purchase,
        });
      }
      await _db.customStatement(
        'UPDATE local_device_state SET next_bill_sequence = ? WHERE device_id = ?',
        [sequence + 1, d.deviceId],
      );
      await _recorder.record(d, actor, now, op, 'confirm_bill', id, {
        'bill_number': number,
        'business_date': date,
        'customer_id': customer,
        'customer_name': input.customerName.trim(),
        'customer_phone': input.customerPhone.trim(),
        'purchase_id': purchase,
        'subtotal': subtotal,
        'discount': input.discount,
        'total': total,
        'paid': billPaid + input.advanceUsed,
        'recoveries': recoveryRecords,
        'previous_due': previousDue,
        'old_recovery': recovery,
        'advance_applied': input.advanceUsed,
        'payments': paymentRecords,
        'commissions': commissionRecords,
        'items': items,
        'ledger': postings,
      });
      return BillSummary(
        id: id,
        number: number,
        date: date,
        customer: input.customerName.trim(),
        customerPhone: input.customerPhone.trim(),
        total: total,
        paid: billPaid + input.advanceUsed,
        previousDue: previousDue,
        oldRecovery: recovery,
        advanceApplied: input.advanceUsed,
        confirmedAt: DateTime.parse(now),
      );
    });
  }

  Future<List<BillSummary>> recent({
    String search = '',
    int offset = 0,
    String startDate = '',
    String endDate = '',
    String status = 'all',
  }) async {
    final d = await _setup.details();
    await _actor(d);
    final term = search.trim().toLowerCase();
    final rows = await _query(
      '''SELECT * FROM (SELECT b.id,b.bill_number,b.business_date,b.customer_name,b.customer_phone,b.confirmed_at,b.created_at,
         coalesce((SELECT sum(p.total_amount) FROM bill_purchases p
           WHERE p.shop_id=b.shop_id AND p.bill_id=b.id),0) AS total,
         coalesce((SELECT sum(p.amount) FROM bill_payments p
           WHERE p.shop_id=b.shop_id AND p.bill_id=b.id AND p.status='confirmed'),0) + coalesce((SELECT sum(a.amount) FROM customer_payment_allocations a JOIN bill_purchases bp ON bp.shop_id=a.shop_id AND bp.id=a.purchase_id JOIN customer_payments cp ON cp.shop_id=a.shop_id AND cp.id=a.payment_id WHERE bp.shop_id=b.shop_id AND bp.bill_id=b.id AND cp.status='confirmed'),0) AS paid
         FROM bills b WHERE b.shop_id=? AND b.status='confirmed'
         AND (? = '' OR instr(lower(b.bill_number), ?) > 0
           OR instr(lower(coalesce(b.customer_name,'')), ?) > 0
           OR instr(coalesce(b.customer_phone,''), ?) > 0
           OR instr(b.business_date, ?) > 0)
         AND (?='' OR b.business_date>=?) AND (?='' OR b.business_date<=?)) AS results
         WHERE (?='all' OR (?='paid' AND paid>=total) OR (?='due' AND paid<total))
         ORDER BY coalesce(confirmed_at,created_at) DESC,id DESC
         LIMIT 30 OFFSET CAST(? AS INTEGER)''',
      [
        d.shopId,
        term,
        term,
        term,
        term,
        term,
        startDate,
        startDate,
        endDate,
        endDate,
        status,
        status,
        status,
        offset.toString(),
      ],
    );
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
            confirmedAt: DateTime.tryParse(
              r.readNullable<String>('confirmed_at') ??
                  r.read<String>('created_at'),
            ),
          ),
        )
        .toList();
  }

  Future<BillReceipt> receipt(String id) async {
    final d = await _setup.details();
    await _actor(d);
    return _db.transaction(() async {
      final rows = await _query(
        '''SELECT b.*, w.name AS worker_name, s.name AS shop_name
           FROM bills b JOIN workers w ON w.shop_id=b.shop_id AND w.id=b.worker_id
           JOIN shops s ON s.id=b.shop_id
           WHERE b.shop_id=? AND b.id=? AND b.status='confirmed' ''',
        [d.shopId, id],
      );
      if (rows.length != 1) {
        throw StateError('Bill nahi mila.');
      }
      final bill = rows.single;
      final purchases = await _query(
        '''SELECT coalesce(sum(subtotal),0) AS subtotal,
           coalesce(sum(discount_amount),0) AS discount,
           coalesce(sum(total_amount),0) AS total
           FROM bill_purchases WHERE shop_id=? AND bill_id=?''',
        [d.shopId, id],
      );
      final items = await _query(
        '''SELECT i.* FROM bill_items i JOIN bill_purchases p
           ON p.shop_id=i.shop_id AND p.id=i.purchase_id
           WHERE p.shop_id=? AND p.bill_id=?
           ORDER BY p.created_at,p.id,i.sort_order,i.id''',
        [d.shopId, id],
      );
      final payments = await _query(
        '''SELECT p.amount,p.status,a.name FROM bill_payments p
           JOIN accounts a ON a.shop_id=p.shop_id AND a.id=p.account_id
           WHERE p.shop_id=? AND p.bill_id=?
           ORDER BY p.created_at,p.id''',
        [d.shopId, id],
      );
      final commissions = await _query(
        '''SELECT p.name,c.amount FROM painter_commissions c
           JOIN bill_painters bp ON bp.shop_id=c.shop_id AND bp.id=c.bill_painter_id
           JOIN painters p ON p.shop_id=bp.shop_id AND p.id=bp.painter_id
           WHERE bp.shop_id=? AND bp.bill_id=? AND c.status='confirmed'
           ORDER BY c.created_at,c.id''',
        [d.shopId, id],
      );
      final allocated = await _query(
        '''SELECT coalesce(sum(a.amount),0) AS amount FROM customer_payment_allocations a JOIN bill_purchases p ON p.shop_id=a.shop_id AND p.id=a.purchase_id JOIN customer_payments cp ON cp.shop_id=a.shop_id AND cp.id=a.payment_id WHERE p.shop_id=? AND p.bill_id=? AND cp.status='confirmed' ''',
        [d.shopId, id],
      );
      final paid =
          payments
              .where((p) => p.read<String>('status') == 'confirmed')
              .fold<int>(0, (sum, p) => sum + p.read<int>('amount')) +
          allocated.single.read<int>('amount');
      final audit = await _query(
        "SELECT after_data FROM audit_history WHERE shop_id=? AND entity_id=? AND action='confirm_bill' ORDER BY created_at LIMIT 1",
        [d.shopId, id],
      );
      final snapshot = audit.isEmpty
          ? <String, dynamic>{}
          : (jsonDecode(audit.single.read<String>('after_data'))
                as Map<String, dynamic>);
      final customerId = bill.readNullable<String>('customer_id');
      int? currentDue;
      if (customerId != null) {
        final balance = (await _query(
          '''SELECT coalesce(sum(e.debit_amount-e.credit_amount),0) AS due
             FROM ledger_entries e JOIN accounts a ON a.shop_id=e.shop_id AND a.id=e.account_id
             WHERE e.shop_id=? AND e.customer_id=? AND a.system_code='customer_receivable' ''',
          [d.shopId, customerId],
        )).single;
        currentDue = balance.read<int>('due');
      }
      return BillReceipt(
        customerCurrentDue: currentDue,
        summary: BillSummary(
          id: id,
          number: bill.read<String>('bill_number'),
          date: bill.read<String>('business_date'),
          customer: bill.readNullable<String>('customer_name') ?? '',
          customerPhone: bill.readNullable<String>('customer_phone') ?? '',
          total: purchases.single.read<int>('total'),
          paid: paid,
          previousDue: snapshot['previous_due'] as int?,
          oldRecovery: (snapshot['old_recovery'] as int?) ?? 0,
          advanceApplied: (snapshot['advance_applied'] as int?) ?? 0,
          confirmedAt: DateTime.tryParse(
            bill.readNullable<String>('confirmed_at') ??
                bill.read<String>('created_at'),
          ),
        ),
        version: bill.read<int>('version'),
        shop: bill.read<String>('shop_name'),
        worker: bill.read<String>('worker_name'),
        phone: bill.readNullable<String>('customer_phone') ?? '',
        subtotal: purchases.single.read<int>('subtotal'),
        discount: purchases.single.read<int>('discount'),
        lines: items
            .map(
              (i) => BillLine(
                product: ProductItem(
                  id: i.readNullable<String>('product_variant_id') ?? '',
                  name: i.read<String>('product_name'),
                  unit: i.read<String>('unit_name'),
                  rate: i.read<int>('sale_rate'),
                  active: true,
                  brand: i.readNullable<String>('brand_name') ?? '',
                  size: i.readNullable<String>('size') ?? '',
                  color: i.readNullable<String>('color') ?? '',
                  grade: i.readNullable<String>('grade') ?? '',
                ),
                quantity: i.read<int>('quantity_milli'),
                rate: i.read<int>('sale_rate'),
              ),
            )
            .toList(),
        commissions: commissions
            .map(
              (c) => ReceiptCommission(
                c.read<String>('name'),
                c.read<int>('amount'),
              ),
            )
            .toList(),
        payments: payments
            .map(
              (p) => ReceiptPayment(
                p.read<String>('name'),
                p.read<int>('amount'),
                p.read<String>('status'),
              ),
            )
            .toList(),
      );
    });
  }

  Future<void> _clearHeld(ActivationDetails d, String id) async {
    final held = await _query(
      "SELECT id FROM bills WHERE shop_id=? AND id=? AND status='held'",
      [d.shopId, id],
    );
    if (held.length != 1) {
      throw StateError('Hold bill dobara load karein.');
    }
    await _db.customStatement(
      '''DELETE FROM bill_items WHERE shop_id=? AND purchase_id IN
         (SELECT id FROM bill_purchases WHERE shop_id=? AND bill_id=?)''',
      [d.shopId, d.shopId, id],
    );
    await _db.customStatement(
      'DELETE FROM bill_purchases WHERE shop_id=? AND bill_id=?',
      [d.shopId, id],
    );
  }

  Future<String> hold(List<BillLine> lines, {String? heldId}) async {
    if (lines.isEmpty ||
        lines.length > 500 ||
        lines.any(
          (line) =>
              line.quantity <= 0 ||
              line.quantity > 999999999 ||
              line.rate <= 0 ||
              line.rate > 99999999999 ||
              line.quantity > _maxSafeInteger ~/ line.rate ||
              line.product.name.trim().isEmpty ||
              line.product.unit.trim().isEmpty,
        )) {
      throw const FormatException('Maal ki quantity aur rate sahi likhein.');
    }
    var total = 0;
    for (final line in lines) {
      total += line.total;
      if (total > 99999999999) {
        throw const FormatException('Bill ki raqam zyada hai.');
      }
    }
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    return _db.transaction(() async {
      final actor = (await _actor(d)).read<String>('id');
      final now = DateTime.now().toUtc().toIso8601String();
      final date = businessDate(now);
      final id = heldId ?? _uuid.v4();
      if (heldId == null) {
        await _db.customStatement(
          '''INSERT INTO bills
             (id,shop_id,worker_id,device_id,business_date,status,created_at,updated_at)
             VALUES (?,?,?,?,?,'held',?,?)''',
          [id, d.shopId, actor, d.deviceId, date, now, now],
        );
      } else {
        await _clearHeld(d, id);
        await _db.customStatement(
          '''UPDATE bills SET updated_at=?,version=version+1
             WHERE shop_id=? AND id=? AND status='held' ''',
          [now, d.shopId, id],
        );
      }
      final purchase = _uuid.v4();
      await _db.customStatement(
        '''INSERT INTO bill_purchases
           (id,shop_id,bill_id,worker_id,device_id,business_date,subtotal,total_amount,created_at,updated_at)
           VALUES (?,?,?,?,?,?,?,?,?,?)''',
        [
          purchase,
          d.shopId,
          id,
          actor,
          d.deviceId,
          date,
          total,
          total,
          now,
          now,
        ],
      );
      final items = <Map<String, Object?>>[];
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final p = line.product;
        final item = _uuid.v4();
        final variant = p.id.isEmpty ? null : p.id;
        await _db.customStatement(
          '''INSERT INTO bill_items
             (id,shop_id,purchase_id,product_variant_id,product_name,brand_name,
              size,color,grade,unit_name,quantity_milli,sale_rate,total_amount,
              sort_order,created_at,updated_at)
             VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)''',
          [
            item,
            d.shopId,
            purchase,
            variant,
            p.name,
            p.brand,
            p.size,
            p.color,
            p.grade,
            p.unit,
            line.quantity,
            line.rate,
            line.total,
            i,
            now,
            now,
          ],
        );
        items.add({
          'id': item,
          'product_variant_id': variant,
          'product_name': p.name,
          'unit_name': p.unit,
          'brand_name': p.brand,
          'size': p.size,
          'color': p.color,
          'grade': p.grade,
          'quantity_milli': line.quantity,
          'sale_rate': line.rate,
          'total_amount': line.total,
          'sort_order': i,
        });
      }
      await _recorder.record(d, actor, now, _uuid.v4(), 'hold_bill', id, {
        'purchase_id': purchase,
        'business_date': date,
        'total': total,
        'items': items,
      });
      return id;
    });
  }

  Future<List<HeldBillSummary>> heldBills() async {
    final d = await _setup.details();
    await _actor(d);
    final rows = await _query(
      '''SELECT b.id,b.updated_at,
         coalesce((SELECT sum(p.total_amount) FROM bill_purchases p
           WHERE p.shop_id=b.shop_id AND p.bill_id=b.id),0) AS total,
         (SELECT count(*) FROM bill_items i JOIN bill_purchases p
           ON p.shop_id=i.shop_id AND p.id=i.purchase_id
           WHERE p.shop_id=b.shop_id AND p.bill_id=b.id) AS item_count,
         coalesce((SELECT i.product_name FROM bill_items i JOIN bill_purchases p
           ON p.shop_id=i.shop_id AND p.id=i.purchase_id
           WHERE p.shop_id=b.shop_id AND p.bill_id=b.id
           ORDER BY p.created_at,p.id,i.sort_order,i.id LIMIT 1),'') AS first_item
         FROM bills b WHERE b.shop_id=? AND b.status='held'
         ORDER BY b.updated_at DESC,b.id DESC LIMIT 100''',
      [d.shopId],
    );
    return rows
        .map(
          (r) => HeldBillSummary(
            id: r.read<String>('id'),
            updatedAt: DateTime.parse(r.read<String>('updated_at')),
            total: r.read<int>('total'),
            itemCount: r.read<int>('item_count'),
            firstItem: r.read<String>('first_item'),
          ),
        )
        .toList();
  }

  Future<HeldBill> loadHeld(String id) async {
    final d = await _setup.details();
    await _actor(d);
    return _db.transaction(() async {
      final bills = await _query(
        "SELECT business_date FROM bills WHERE shop_id=? AND id=? AND status='held'",
        [d.shopId, id],
      );
      if (bills.length != 1) {
        throw StateError('Hold bill nahi mila.');
      }
      final rows = await _query(
        '''SELECT i.* FROM bill_items i JOIN bill_purchases p
           ON p.shop_id=i.shop_id AND p.id=i.purchase_id
           WHERE p.shop_id=? AND p.bill_id=? ORDER BY i.sort_order,i.id''',
        [d.shopId, id],
      );
      final lines = rows
          .map(
            (i) => BillLine(
              product: ProductItem(
                id: i.readNullable<String>('product_variant_id') ?? '',
                name: i.read<String>('product_name'),
                unit: i.read<String>('unit_name'),
                rate: i.read<int>('sale_rate'),
                active: true,
                brand: i.readNullable<String>('brand_name') ?? '',
                size: i.readNullable<String>('size') ?? '',
                color: i.readNullable<String>('color') ?? '',
                grade: i.readNullable<String>('grade') ?? '',
              ),
              quantity: i.read<int>('quantity_milli'),
              rate: i.read<int>('sale_rate'),
            ),
          )
          .toList();
      return HeldBill(
        id,
        bills.single.read<String>('business_date'),
        lines.fold<int>(0, (sum, line) => sum + line.total),
        lines,
      );
    });
  }

  Future<void> deleteHeld(String id) async {
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    await _db.transaction(() async {
      final actor = (await _actor(d)).read<String>('id');
      final rows = await _query(
        "SELECT status FROM bills WHERE shop_id=? AND id=?",
        [d.shopId, id],
      );
      if (rows.length != 1) {
        throw StateError('Hold bill nahi mila.');
      }
      if (rows.single.read<String>('status') == 'deleted') {
        return;
      }
      if (rows.single.read<String>('status') != 'held') {
        throw StateError('Sirf hold bill delete ho sakta hai.');
      }
      final now = DateTime.now().toUtc().toIso8601String();
      await _db.customStatement(
        "UPDATE bills SET status='deleted',updated_at=?,version=version+1 WHERE shop_id=? AND id=? AND status='held'",
        [now, d.shopId, id],
      );
      await _recorder.record(
        d,
        actor,
        now,
        _uuid.v4(),
        'delete_held_bill',
        id,
        {'status': 'deleted'},
      );
    });
  }

  Future<void> correctBill(String id, BillCorrection input) async {
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    if (input.lines.isEmpty ||
        input.lines.length > 500 ||
        input.lines.any(
          (l) =>
              l.quantity <= 0 ||
              l.rate <= 0 ||
              l.quantity > 999999999 ||
              l.rate > 99999999999 ||
              l.quantity > _maxSafeInteger ~/ l.rate,
        )) {
      throw const FormatException('Quantity aur rate check karein.');
    }
    var subtotal = 0;
    for (final line in input.lines) {
      subtotal += line.total;
      if (subtotal > 99999999999) {
        throw const FormatException('Bill ki raqam zyada hai.');
      }
    }
    final total = subtotal - input.discount;
    if (input.discount < 0 ||
        total <= 0 ||
        input.paid < 0 ||
        input.paid > total) {
      throw const FormatException('Bill aur payment ki raqam check karein.');
    }
    await _db.transaction(() async {
      final actor = (await _actor(d)).read<String>('id');
      final now = DateTime.now().toUtc().toIso8601String();
      final bills = await _query(
        "SELECT * FROM bills WHERE shop_id=? AND id=? AND status='confirmed'",
        [d.shopId, id],
      );
      if (bills.length != 1 ||
          bills.single.read<int>('version') != input.version) {
        throw StateError('Bill dobara open karein.');
      }
      final bill = bills.single;
      final date = bill.read<String>('business_date');
      final number = bill.read<String>('bill_number');
      final customer = bill.readNullable<String>('customer_id');
      if (input.paid < total && customer == null) {
        throw StateError('Udhaar ke liye registered customer zaroori hai.');
      }
      final purchases = await _query(
        'SELECT * FROM bill_purchases WHERE shop_id=? AND bill_id=?',
        [d.shopId, id],
      );
      final linked = await _query(
        '''SELECT 1 FROM returns WHERE shop_id=? AND (bill_id=? OR exchange_bill_id=?)
           UNION ALL SELECT 1 FROM customer_payment_allocations a
           JOIN bill_purchases p ON p.shop_id=a.shop_id AND p.id=a.purchase_id
           WHERE p.shop_id=? AND p.bill_id=?
           UNION ALL SELECT 1 FROM painter_commissions c JOIN bill_painters p
           ON p.shop_id=c.shop_id AND p.id=c.bill_painter_id
           WHERE p.shop_id=? AND p.bill_id=? LIMIT 1''',
        [d.shopId, id, id, d.shopId, id, d.shopId, id],
      );
      if (purchases.length != 1 || linked.isNotEmpty) {
        throw StateError(
          'Is bill mein commission, return ya recovery hai. Filhal correction available nahi.',
        );
      }
      final purchase = purchases.single;
      final purchaseId = purchase.read<String>('id');
      final payments = await _query(
        "SELECT * FROM bill_payments WHERE shop_id=? AND bill_id=? AND status<>'cancelled'",
        [d.shopId, id],
      );
      if (payments.length > 1 ||
          payments.any((p) => p.read<String>('status') != 'confirmed')) {
        throw StateError(
          'Split ya pending payment wale bill ki correction filhal available nahi.',
        );
      }
      final oldPaid = payments.isEmpty
          ? 0
          : payments.single.read<int>('amount');
      if (input.paid != oldPaid) {
        throw StateError(
          'Wasool raqam change nahi kar sakte. Payment correction Khata mein hogi.',
        );
      }
      final oldItems = await _query(
        'SELECT * FROM bill_items WHERE shop_id=? AND purchase_id=? ORDER BY sort_order,id',
        [d.shopId, purchaseId],
      );
      final oldTotal = purchase.read<int>('total_amount');
      // Preserve actual receipts. Only sale value is corrected.
      if (customer == null && total != oldPaid) {
        throw StateError(
          'Cash bill ka total wasool raqam ke barabar hona chahiye.',
        );
      }
      final op = _uuid.v4();
      final postings = <Map<String, Object?>>[];
      if (total != oldTotal) {
        final originals = await _query(
          '''SELECT t.id FROM financial_transactions t
             WHERE t.shop_id=? AND t.source_id=? AND t.transaction_type='bill_sale'
             AND t.reversal_of_id IS NULL AND NOT EXISTS (
               SELECT 1 FROM financial_transactions r
               WHERE r.shop_id=t.shop_id AND r.reversal_of_id=t.id)''',
          [d.shopId, id],
        );
        if (originals.length != 1 || customer == null) {
          throw StateError('Sale ki ledger entry check karein.');
        }
        final original = originals.single.read<String>('id');
        final entries = await _query(
          'SELECT * FROM ledger_entries WHERE shop_id=? AND transaction_id=?',
          [d.shopId, original],
        );
        if (entries.length != 2) {
          throw StateError('Ledger entry check karein.');
        }
        final debit = entries.singleWhere(
          (e) => e.read<int>('debit_amount') > 0,
        );
        final credit = entries.singleWhere(
          (e) => e.read<int>('credit_amount') > 0,
        );
        if (debit.read<int>('debit_amount') != oldTotal ||
            credit.read<int>('credit_amount') != oldTotal ||
            debit.readNullable<String>('customer_id') != customer) {
          throw StateError('Ledger raqam check karein.');
        }
        postings.add(
          await _ledger.post(
            d,
            actor,
            now,
            op,
            id,
            'bill_sale_reversal',
            'Bill $number correction',
            credit.read<String>('account_id'),
            debit.read<String>('account_id'),
            oldTotal,
            reversalOf: original,
            date: date,
            creditCustomerId: customer,
          ),
        );
        postings.add(
          await _ledger.post(
            d,
            actor,
            now,
            op,
            id,
            'bill_sale',
            'Bill $number corrected',
            debit.read<String>('account_id'),
            credit.read<String>('account_id'),
            total,
            date: date,
            debitCustomerId: customer,
          ),
        );
      }
      await _db.customStatement(
        'UPDATE bill_purchases SET subtotal=?,discount_type=?,discount_value=?,discount_amount=?,total_amount=?,updated_at=?,version=version+1 WHERE shop_id=? AND id=?',
        [
          subtotal,
          input.discount == 0 ? 'none' : 'fixed',
          input.discount,
          input.discount,
          total,
          now,
          d.shopId,
          purchaseId,
        ],
      );
      await _db.customStatement(
        'DELETE FROM bill_items WHERE shop_id=? AND purchase_id=?',
        [d.shopId, purchaseId],
      );
      final items = <Map<String, Object?>>[];
      for (var i = 0; i < input.lines.length; i++) {
        final line = input.lines[i];
        final p = line.product;
        final item = _uuid.v4();
        await _db.customStatement(
          '''INSERT INTO bill_items (id,shop_id,purchase_id,product_variant_id,product_name,brand_name,size,color,grade,unit_name,
             quantity_milli,sale_rate,total_amount,sort_order,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)''',
          [
            item,
            d.shopId,
            purchaseId,
            p.id.isEmpty ? null : p.id,
            p.name,
            p.brand,
            p.size,
            p.color,
            p.grade,
            p.unit,
            line.quantity,
            line.rate,
            line.total,
            i,
            now,
            now,
          ],
        );
        items.add({
          'id': item,
          'product_variant_id': p.id.isEmpty ? null : p.id,
          'product_name': p.name,
          'brand_name': p.brand,
          'size': p.size,
          'color': p.color,
          'grade': p.grade,
          'unit_name': p.unit,
          'quantity_milli': line.quantity,
          'sale_rate': line.rate,
          'total_amount': line.total,
          'sort_order': i,
        });
      }
      await _db.customStatement(
        'UPDATE bills SET updated_at=?,version=version+1 WHERE shop_id=? AND id=?',
        [now, d.shopId, id],
      );
      await _recorder.record(
        d,
        actor,
        now,
        op,
        'correct_bill',
        id,
        {
          'purchase_id': purchaseId,
          'subtotal': subtotal,
          'discount': input.discount,
          'total': total,
          'items': items,
          'ledger': postings,
          'version': input.version + 1,
        },
        before: {
          'purchase': purchase.data,
          'items': oldItems.map((i) => i.data).toList(),
          'version': input.version,
        },
      );
    });
  }
}
