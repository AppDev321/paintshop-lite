import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/database_provider.dart';
import '../../../core/database/operation_recorder.dart';
import '../../../core/finance/ledger_repository.dart';
import '../../../core/finance/account_balances.dart';
import '../../activation/data/activation_storage.dart';
import '../../accounts/data/accounts_service.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../subscription/data/license_write_guard.dart';
import '../models/daily_report.dart';

final reportsRepositoryProvider = Provider<ReportsRepository>(
  (ref) => ReportsRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
    ref.watch(licenseWriteGuardProvider),
  ),
);

class ReportsRepository {
  ReportsRepository(this.db, this.setup, this.guard);

  final AppDatabase db;
  final ShopSetupService setup;
  final LicenseWriteGuard guard;
  static const _uuid = Uuid();

  Future<List<QueryRow>> _query(String sql, List<String> args) => db
      .customSelect(
        sql,
        variables: args.map((value) => Variable<String>(value)).toList(),
      )
      .get();

  Future<(ActivationDetails, String)> _actor() async {
    final details = await setup.details();
    final rows = await _query(
      '''SELECT w.id
         FROM local_device_state s
         JOIN shop_devices d ON d.id = s.device_id
         JOIN workers w ON w.shop_id = d.shop_id
           AND w.id = s.last_selected_worker_id
         WHERE d.shop_id = ? AND d.id = ? AND d.auth_user_id = ?
           AND d.status = 'active' AND w.status = 'active' ''',
      [details.shopId, details.deviceId, details.authUserId],
    );
    if (rows.length != 1) {
      throw StateError('Worker dobara select karein.');
    }
    return (details, rows.single.read<String>('id'));
  }

  String _endExclusive(String date) =>
      DateTime.parse('${date}T00:00:00Z')
          .add(const Duration(days: 1))
          .subtract(const Duration(hours: 5))
          .toIso8601String();

  Future<List<String>> historyDays(
    String start,
    String end, {
    String before = '',
  }) async {
    final (details, _) = await _actor();
    final rows = await _query(
      '''SELECT business_date FROM (
        SELECT business_date FROM financial_transactions WHERE shop_id=?
        UNION SELECT business_date FROM daily_openings WHERE shop_id=?
        UNION SELECT business_date FROM daily_closings WHERE shop_id=?
      ) WHERE business_date BETWEEN ? AND ?
        AND (?='' OR business_date<?)
      ORDER BY business_date DESC LIMIT 21''',
      [
        details.shopId,
        details.shopId,
        details.shopId,
        start,
        end,
        before,
        before,
      ],
    );
    return rows.map((row) => row.read<String>('business_date')).toList();
  }

  Future<DailyReport> summary(String startDate, String endDate) async {
    if (DateTime.tryParse(startDate) == null ||
        DateTime.tryParse(endDate) == null ||
        startDate.compareTo(endDate) > 0) {
      throw const FormatException('Report ki tareekh check karein.');
    }

    final (details, _) = await _actor();
    final shopId = details.shopId;
    final dates = [shopId, startDate, endDate];

    final sales = (await _query(
      '''SELECT coalesce(sum(p.total_amount), 0) AS amount,
                count(DISTINCT b.id) AS bill_count
         FROM bills b
         JOIN bill_purchases p
           ON p.shop_id = b.shop_id AND p.bill_id = b.id
         WHERE b.shop_id = ? AND b.status = 'confirmed'
           AND p.business_date BETWEEN ? AND ?''',
      dates,
    )).single;

    final billReceived = await _sum('''SELECT coalesce(sum(amount), 0) AS amount
         FROM bill_payments
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''', dates);

    final customerPayments = (await _query('''SELECT
           coalesce(sum(CASE WHEN payment_type = 'recovery' THEN amount ELSE 0 END), 0) AS recovery,
           coalesce(sum(CASE WHEN payment_type = 'advance' THEN amount ELSE 0 END), 0) AS advance,
           coalesce(sum(CASE WHEN payment_type IN ('advance_refund','return_refund') THEN amount ELSE 0 END), 0) AS refund
         FROM customer_payments
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''', dates)).single;

    // Net receivable created by sales and their direct settlements only.
    // Old debt recovery and returns are separate report metrics.
    final credit = (await _query('''SELECT
      coalesce(sum(CASE WHEN t.transaction_type IN ('bill_sale','bill_sale_reversal','bill_payment','bill_payment_reversal','customer_advance_offset') THEN l.debit_amount-l.credit_amount ELSE 0 END),0) AS new_credit,
      coalesce(sum(CASE WHEN t.transaction_type='customer_advance_offset' THEN l.credit_amount-l.debit_amount ELSE 0 END),0) AS advance_applied
      FROM financial_transactions t
      JOIN ledger_entries l ON l.shop_id=t.shop_id AND l.transaction_id=t.id
      JOIN accounts a ON a.shop_id=l.shop_id AND a.id=l.account_id
      WHERE t.shop_id=? AND t.business_date BETWEEN ? AND ?
        AND a.system_code='customer_receivable' ''', dates)).single;

    final returns = await _sum(
      '''SELECT coalesce(sum(total_amount), 0) AS amount
         FROM returns
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''',
      dates,
    );

    final refundPaid = await _sum('''SELECT coalesce(sum(amount), 0) AS amount
         FROM return_settlements
         WHERE shop_id = ? AND status = 'confirmed'
           AND settlement_type IN ('cash_refund','account_refund')
           AND business_date BETWEEN ? AND ?''', dates);

    final expenses = await _sum('''SELECT coalesce(sum(amount), 0) AS amount
         FROM expenses
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''', dates);

    final expenseCategoryRows = await _query(
      '''WITH dates AS (SELECT ? AS shop, ? AS first_day, ? AS last_day)
         SELECT coalesce(c.name,'Other') AS name,
           sum(CASE WHEN e.business_date>=d.first_day THEN e.amount ELSE 0 END) AS amount,
           sum(coalesce(p.paid_period,0)) AS paid,
           sum(max(e.amount-coalesce(p.paid_total,0),0)) AS pending
         FROM expenses e CROSS JOIN dates d
         LEFT JOIN expense_categories c ON c.shop_id=e.shop_id AND c.id=e.category_id
         LEFT JOIN (
           SELECT p.shop_id,p.expense_id,sum(p.amount) AS paid_total,
             sum(CASE WHEN p.business_date>=d.first_day THEN p.amount ELSE 0 END) AS paid_period
           FROM expense_payments p CROSS JOIN dates d
           WHERE p.shop_id=d.shop AND p.status='confirmed' AND p.business_date<=d.last_day
           GROUP BY p.shop_id,p.expense_id
         ) p ON p.shop_id=e.shop_id AND p.expense_id=e.id
         WHERE e.shop_id=d.shop AND e.status='confirmed' AND e.business_date<=d.last_day
         GROUP BY c.id,c.name
         HAVING amount<>0 OR paid<>0 OR pending<>0
         ORDER BY amount DESC''',
      dates,
    );
    final expensesPaid = expenseCategoryRows.fold<int>(
      0,
      (sum, row) => sum + row.read<int>('paid'),
    );

    final painterRows = await _query(
      '''SELECT p.id, p.name,
           count(DISTINCT CASE WHEN c.id IS NOT NULL THEN bp.bill_id END) AS bill_count,
           coalesce(sum(c.amount), 0) - coalesce((
             SELECT sum(a.amount) FROM return_commission_adjustments a
             JOIN painter_commissions pc ON pc.shop_id = a.shop_id
               AND pc.id = a.commission_id
             JOIN bill_painters pb ON pb.shop_id=pc.shop_id
               AND pb.id=pc.bill_painter_id
             WHERE a.shop_id = p.shop_id AND pb.painter_id=p.id
               AND pc.business_date BETWEEN ? AND ? AND a.created_at <= ?
           ), 0) AS commission,
           coalesce((SELECT sum(pp.amount) FROM painter_payments pp
             WHERE pp.shop_id = p.shop_id AND pp.painter_id = p.id
               AND pp.payment_type IN ('payment','advance')
               AND pp.status = 'confirmed' AND pp.business_date BETWEEN ? AND ?), 0) AS paid,
           coalesce((SELECT sum(pp.amount) FROM painter_payments pp
             WHERE pp.shop_id = p.shop_id AND pp.painter_id = p.id
               AND pp.payment_type = 'recovery' AND pp.status = 'confirmed'
               AND pp.business_date BETWEEN ? AND ?), 0) AS recovery
         FROM painters p
         LEFT JOIN bill_painters bp ON bp.shop_id = p.shop_id AND bp.painter_id = p.id
         LEFT JOIN painter_commissions c ON c.shop_id = bp.shop_id
           AND c.bill_painter_id = bp.id AND c.status = 'confirmed'
           AND c.business_date BETWEEN ? AND ?
         WHERE p.shop_id = ? AND (
           c.id IS NOT NULL OR EXISTS (
             SELECT 1 FROM painter_payments pp
             WHERE pp.shop_id=p.shop_id AND pp.painter_id=p.id
               AND pp.status='confirmed' AND pp.business_date BETWEEN ? AND ?
           )
         )
         GROUP BY p.id ORDER BY commission DESC, p.name COLLATE NOCASE''',
      [
        startDate,
        endDate,
        _endExclusive(endDate),
        startDate,
        endDate,
        startDate,
        endDate,
        startDate,
        endDate,
        shopId,
        startDate,
        endDate,
      ],
    );

    final owner = (await _query('''SELECT
           coalesce(sum(CASE WHEN transaction_type = 'contribution' THEN amount ELSE 0 END), 0) AS contribution,
           coalesce(sum(CASE WHEN transaction_type = 'withdrawal' THEN amount ELSE 0 END), 0) AS withdrawal,
           coalesce(sum(CASE WHEN transaction_type IN ('other_payment','reimbursement') THEN amount ELSE 0 END), 0) AS other_payment
         FROM owner_transactions
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''', dates)).single;

    final transfers = await _sum(
      '''SELECT coalesce(sum(amount), 0) AS amount FROM account_transfers
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''',
      dates,
    );

    final workerSettlements = await _sum(
      '''SELECT coalesce(sum(t.amount),0) AS amount
         FROM account_transfers t
         JOIN accounts f ON f.shop_id=t.shop_id AND f.id=t.from_account_id
         JOIN accounts a ON a.shop_id=t.shop_id AND a.id=t.to_account_id
         WHERE t.shop_id=? AND t.status='confirmed'
           AND t.business_date BETWEEN ? AND ?
           AND (f.worker_id IS NOT NULL OR a.worker_id IS NOT NULL)''',
      dates,
    );

    final balanceRows = await AccountBalances(db)
        .period(shopId, startDate, endDate);
    final accounts = _accountReports(balanceRows);
    final workers = await _workerReports(shopId, startDate, endDate);
    final corrections = await _corrections(shopId, startDate, endDate);
    final sync = await _syncStatus(shopId);

    final cashRows = await _query(
      '''SELECT kind, person, sum(amount) AS amount FROM (
      SELECT t.transaction_type AS kind,
      CASE WHEN t.transaction_type='expense_payment' AND ?=? THEN coalesce(e.name,'') ELSE '' END AS person,
      sum(l.debit_amount-l.credit_amount) AS amount
      FROM financial_transactions t JOIN ledger_entries l ON l.shop_id=t.shop_id AND l.transaction_id=t.id
      JOIN accounts a ON a.shop_id=l.shop_id AND a.id=l.account_id
      LEFT JOIN expenses e ON e.shop_id=t.shop_id AND e.id=t.source_id AND t.transaction_type='expense_payment'
      WHERE t.shop_id=? AND t.business_date BETWEEN ? AND ? AND a.account_category IN ('cash','bank','wallet')
      AND t.transaction_type<>'daily_opening_reconcile'
      AND NOT EXISTS (SELECT 1 FROM daily_openings o WHERE o.shop_id=l.shop_id AND o.account_id=l.account_id AND o.business_date=? AND t.business_date=o.business_date AND t.created_at<=o.created_at)
      GROUP BY t.id,t.transaction_type HAVING sum(l.debit_amount-l.credit_amount)<>0
      ) GROUP BY kind, person, CASE WHEN amount>0 THEN 1 ELSE 0 END ORDER BY kind,person''',
      [startDate, endDate, ...dates, startDate],
    );
    final cashMovements = cashRows
        .map(
          (x) => CashMovement(
            x.read<String>('kind'),
            x.read<String>('person'),
            x.read<int>('amount'),
          ),
        )
        .toList();
    final businessRows = balanceRows.where(
      (row) => [
        'cash',
        'bank',
        'wallet',
      ].contains(row.read<String>('account_category')),
    );
    final opening = businessRows.fold<int>(
      0,
      (sum, row) => sum + row.read<int>('opening'),
    );
    final closing = businessRows.fold<int>(
      0,
      (sum, row) => sum + row.read<int>('closing'),
    );
    final returnOffset = await _sum(
      '''SELECT coalesce(sum(amount),0) AS amount FROM return_settlements WHERE shop_id=? AND business_date BETWEEN ? AND ? AND status='confirmed' AND settlement_type='credit_offset' ''',
      dates,
    );
    return DailyReport(
      cashMovements: cashMovements,
      businessOpening: opening,
      businessBalance: closing,
      returnOffset: returnOffset,
      startDate: startDate,
      endDate: endDate,
      billCount: sales.read<int>('bill_count'),
      sales: sales.read<int>('amount'),
      billReceived: billReceived,
      newCredit: credit.read<int>('new_credit'),
      advanceApplied: credit.read<int>('advance_applied'),
      customerRecovery: customerPayments.read<int>('recovery'),
      customerAdvance: customerPayments.read<int>('advance'),
      customerRefund: customerPayments.read<int>('refund'),
      returnTotal: returns,
      refundPaid: refundPaid,
      expenses: expenses,
      expensesPaid: expensesPaid,
      painterCommission: painterRows.fold<int>(
        0,
        (sum, r) => sum + r.read<int>('commission'),
      ),
      painterPaid: painterRows.fold<int>(
        0,
        (sum, r) => sum + r.read<int>('paid'),
      ),
      painterRecovery: painterRows.fold<int>(
        0,
        (sum, r) => sum + r.read<int>('recovery'),
      ),
      ownerContribution: owner.read<int>('contribution'),
      ownerWithdrawal: owner.read<int>('withdrawal'),
      otherPayments: owner.read<int>('other_payment'),
      transfers: transfers,
      workerSettlements: workerSettlements,
      accounts: accounts,
      painters: painterRows
          .map(
            (r) => PainterDailyReport(
              id: r.read<String>('id'),
              name: r.read<String>('name'),
              billCount: r.read<int>('bill_count'),
              commission: r.read<int>('commission'),
              paid: r.read<int>('paid'),
              recovery: r.read<int>('recovery'),
            ),
          )
          .toList(),
      workers: workers,
      expenseCategories: expenseCategoryRows
          .map(
            (r) => ExpenseCategoryReport(
              name: r.read<String>('name'),
              amount: r.read<int>('amount'),
              paid: r.read<int>('paid'),
              outstanding: r.read<int>('pending'),
            ),
          )
          .toList(),
      corrections: corrections,
      sync: sync,
    );
  }

  List<AccountDailyReport> _accountReports(List<QueryRow> rows) => rows
      .where((r) {
        final category = r.read<String>('account_category');
        return r.read<int>('is_active') == 1 &&
            (category == 'bank' ||
                category == 'wallet' ||
                (category == 'cash' &&
                    r.readNullable<String>('worker_role') == 'owner'));
      })
      .map((r) {
        final opening = r.read<int>('opening');
        final incoming = r.read<int>('incoming');
        final outgoing = r.read<int>('outgoing');
        final closing = r.read<int>('closing');
        final category = r.read<String>('account_category');
        return AccountDailyReport(
          id: r.read<String>('id'),
          name: category == 'cash' ? 'Cash in Hand' : r.read<String>('name'),
          category: category,
          opening: opening,
          incoming: incoming,
          outgoing: outgoing,
          expected: closing,
          actualClosing: r.read<int>('actual_closing'),
          hasOpening: r.read<int>('has_opening') == 1,
          hasClosing: r.read<int>('has_closing') == 1,
          ledgerBalance: closing,
          fullIncoming: incoming,
          fullOutgoing: outgoing,
        );
      })
      .toList();

  Future<List<WorkerFundsReport>> _workerReports(
    String shopId,
    String startDate,
    String endDate,
  ) async {
    final rows = await _query(
      '''SELECT w.id,w.name,w.status,a.id AS account_id,
           coalesce(sum(CASE WHEN t.business_date<=? THEN l.debit_amount-l.credit_amount ELSE 0 END),0) AS balance,
           coalesce(sum(CASE WHEN t.business_date BETWEEN ? AND ?
             THEN l.debit_amount ELSE 0 END),0) AS incoming,
           coalesce(sum(CASE WHEN t.business_date BETWEEN ? AND ?
             THEN l.credit_amount ELSE 0 END),0) AS outgoing
         FROM workers w
         JOIN accounts a ON a.shop_id=w.shop_id AND a.worker_id=w.id
           AND a.account_category='cash'
         LEFT JOIN ledger_entries l ON l.shop_id=a.shop_id AND l.account_id=a.id
         LEFT JOIN financial_transactions t ON t.shop_id=l.shop_id AND t.id=l.transaction_id
         WHERE w.shop_id=? AND w.role<>'owner'
         GROUP BY w.id,a.id,w.status ORDER BY w.status='active' DESC,w.name COLLATE NOCASE''',
      [endDate, startDate, endDate, startDate, endDate, shopId],
    );
    return rows
        .map(
          (r) => WorkerFundsReport(
            id: r.read<String>('id'),
            accountId: r.read<String>('account_id'),
            name: r.read<String>('name'),
            active: r.read<String>('status') == 'active',
            balance: r.read<int>('balance'),
            incoming: r.read<int>('incoming'),
            outgoing: r.read<int>('outgoing'),
          ),
        )
        .toList();
  }

  Future<SyncReportStatus> _syncStatus(String shopId) async {
    final rows = await _query(
      '''SELECT
           coalesce(sum(CASE WHEN status IN ('pending','processing') THEN 1 ELSE 0 END),0) AS pending,
           coalesce(sum(CASE WHEN status='failed' THEN 1 ELSE 0 END),0) AS failed,
           coalesce(sum(CASE WHEN status='conflict' THEN 1 ELSE 0 END),0) AS conflicts
         FROM sync_outbox WHERE shop_id=?''',
      [shopId],
    );
    final state = await _query(
      'SELECT last_synced_at FROM sync_state WHERE shop_id=?',
      [shopId],
    );
    final row = rows.single;
    return SyncReportStatus(
      pending: row.read<int>('pending'),
      failed: row.read<int>('failed'),
      conflicts: row.read<int>('conflicts'),
      lastSyncedAt: state.isEmpty
          ? null
          : state.single.readNullable<String>('last_synced_at'),
    );
  }

  Future<List<Map<String, Object?>>> openingAccounts() async {
    final (details, _) = await _actor();
    final date = businessDate(DateTime.now().toUtc().toIso8601String());
    final rows = await _query(
      '''SELECT a.id,CASE WHEN a.account_category='cash' AND w.role='owner' THEN 'Cash in Hand' ELSE a.name END AS name,
           coalesce((SELECT sum(l.debit_amount-l.credit_amount) FROM ledger_entries l WHERE l.shop_id=a.shop_id AND l.account_id=a.id),0) AS balance,
           (SELECT c.actual_amount FROM daily_closings c
             WHERE c.shop_id=a.shop_id AND c.account_id=a.id
               AND c.business_date=date(?,'-1 day')) AS previous_closing,
           CASE WHEN EXISTS (SELECT 1 FROM daily_closings c
             WHERE c.shop_id=a.shop_id AND c.account_id=a.id
               AND c.business_date=date(?,'-1 day')) THEN 1 ELSE 0 END AS has_previous_closing
         FROM accounts a
         LEFT JOIN workers w ON w.shop_id=a.shop_id AND w.id=a.worker_id
         WHERE a.shop_id=? AND a.is_active=1
           AND (a.account_category IN ('bank','wallet')
             OR (a.account_category='cash' AND w.role='owner'))
           AND NOT EXISTS (SELECT 1 FROM daily_openings o
             WHERE o.shop_id=a.shop_id AND o.account_id=a.id
               AND o.business_date=?)
         ORDER BY a.name COLLATE NOCASE''',
      [date, date, details.shopId, date],
    );
    return rows
        .map(
          (r) => {
            'id': r.read<String>('id'),
            'name': r.read<String>('name'),
            'previous': r.readNullable<int>('previous_closing') ?? 0,
            'balance': r.read<int>('balance'),
            'hasPrevious': r.read<int>('has_previous_closing') == 1,
          },
        )
        .toList();
  }

  Future<void> saveClosings(
    Map<String, int> amounts, {
    int withdrawal = 0,
  }) async {
    final (details, actor) = await _actor();
    await guard.requireWrite(shopId: details.shopId);
    final now = DateTime.now().toUtc().toIso8601String();
    final date = businessDate(now);
    if (amounts.values.any((v) => v < 0 || v > 99999999999)) {
      throw const FormatException('Closing balance sahi likhein.');
    }
    await db.transaction(() async {
      if (withdrawal < 0 || withdrawal > 99999999999) {
        throw const FormatException('Raqam sahi likhein.');
      }
      final before = await summary(date, date);
      if (withdrawal > 0) {
        final cash = before.accounts
            .where((a) => a.category == 'cash')
            .toList();
        if (cash.length != 1 || cash.single.hasClosing) {
          throw StateError(
            'Aaj ki closing pehle hi darj hai ya cash account nahi mila.',
          );
        }
        await AccountsService(db, setup, guard).ownerFunds(
          cash.single.id,
          'withdrawal',
          withdrawal,
          'Shop band karte waqt malik ghar le gaya',
        );
      }
      final report = await summary(date, date);
      final missing = report.accounts.where((a) => !a.hasOpening).toList();
      if (missing.isNotEmpty) {
        throw StateError('Pehle tamam accounts ka opening balance likhein.');
      }
      if (report.accounts.any((account) => !amounts.containsKey(account.id))) {
        throw StateError('Tamam accounts ka actual closing balance likhein.');
      }
      for (final account in report.accounts) {
        final actual = amounts[account.id]!;
        final existing = await _query(
          'SELECT id FROM daily_closings WHERE shop_id=? AND account_id=? AND business_date=?',
          [details.shopId, account.id, date],
        );
        final id = existing.isEmpty
            ? _uuid.v4()
            : existing.single.read<String>('id');
        if (existing.isEmpty) {
          await db.customStatement(
            '''INSERT INTO daily_closings
              (id,shop_id,worker_id,device_id,business_date,account_id,
               expected_amount,actual_amount,created_at,updated_at)
              VALUES (?,?,?,?,?,?,?,?,?,?)''',
            [
              id,
              details.shopId,
              actor,
              details.deviceId,
              date,
              account.id,
              account.expected,
              actual,
              now,
              now,
            ],
          );
        } else {
          await db.customStatement(
            '''UPDATE daily_closings SET expected_amount=?,actual_amount=?,
               updated_at=?,version=version+1 WHERE shop_id=? AND id=?''',
            [
              account.expected,
              actual,
              now,
              details.shopId,
              existing.single.read<String>('id'),
            ],
          );
        }
        await OperationRecorder(db)
            .record(details, actor, now, _uuid.v4(), 'daily_closing', id, {
              'account_id': account.id,
              'expected': account.expected,
              'actual': actual,
              'difference': actual - account.expected,
              'date': date,
            });
      }
    });
  }

  Future<void> recordOtherPayment({
    required String accountId,
    required int amount,
    required String reason,
  }) async {
    final note = reason.trim();
    if (amount <= 0 || amount > 99999999999 || note.isEmpty) {
      throw const FormatException('Raqam aur wajah lazmi likhein.');
    }
    final (details, actor) = await _actor();
    await guard.requireWrite(shopId: details.shopId);
    await db.transaction(() async {
      final now = DateTime.now().toUtc().toIso8601String();
      final accounts = await _query(
        '''SELECT a.id FROM accounts a
           LEFT JOIN workers w ON w.shop_id=a.shop_id AND w.id=a.worker_id
           WHERE a.shop_id=? AND a.id=? AND a.is_active=1
             AND (a.account_category IN ('bank','wallet')
               OR (a.account_category='cash' AND w.role='owner'))''',
        [details.shopId, accountId],
      );
      if (accounts.length != 1) {
        throw StateError('Shop ka payment account select karein.');
      }
      var system = await _query(
        "SELECT id FROM accounts WHERE shop_id=? AND system_code='other_payment_expense'",
        [details.shopId],
      );
      if (system.isEmpty) {
        final id = _uuid.v4();
        await db.customStatement(
          '''INSERT INTO accounts
             (id,shop_id,name,account_type,account_category,system_code,created_at,updated_at)
             VALUES (?,?,?,'expense','system','other_payment_expense',?,?)''',
          [id, details.shopId, 'Doosri Payment', now, now],
        );
        system = await _query(
          "SELECT id FROM accounts WHERE shop_id=? AND system_code='other_payment_expense'",
          [details.shopId],
        );
      }
      final expenseAccount = system.single.read<String>('id');
      final id = _uuid.v4();
      final operation = _uuid.v4();
      await db.customStatement(
        '''INSERT INTO owner_transactions
          (id,shop_id,worker_id,device_id,business_date,account_id,
           transaction_type,amount,reason,created_at,updated_at)
          VALUES (?,?,?,?,?,?,'other_payment',?,?,?,?)''',
        [
          id,
          details.shopId,
          actor,
          details.deviceId,
          businessDate(now),
          accountId,
          amount,
          note,
          now,
          now,
        ],
      );
      final ledger = await LedgerRepository(db).post(
        details,
        actor,
        now,
        operation,
        id,
        'other_payment',
        note,
        expenseAccount,
        accountId,
        amount,
      );
      await OperationRecorder(db)
          .record(details, actor, now, operation, 'other_payment', id, {
            'account_id': accountId,
            'amount': amount,
            'reason': note,
            'ledger': ledger,
          }, reason: note);
    });
  }

  Future<List<WorkerLedgerEntry>> workerHistory(String workerId) async {
    final (details, _) = await _actor();
    final rows = await _query(
      '''SELECT t.business_date,t.description,t.transaction_type,t.source_id,
           coalesce(w.name,'') AS actor,
           coalesce((SELECT group_concat(o.name, ', ') FROM ledger_entries le JOIN accounts o ON o.shop_id=le.shop_id AND o.id=le.account_id WHERE le.shop_id=l.shop_id AND le.transaction_id=l.transaction_id AND le.account_id<>l.account_id AND o.account_category<>'system'),'') AS counterpart,
           sum(l.debit_amount-l.credit_amount) OVER (ORDER BY t.created_at,l.id ROWS UNBOUNDED PRECEDING) AS running_balance,
           CASE WHEN t.transaction_type='worker_settlement' AND x.status='confirmed' THEN 1 ELSE 0 END AS can_correct,
           l.debit_amount,l.credit_amount
         FROM accounts a
         JOIN ledger_entries l ON l.shop_id=a.shop_id AND l.account_id=a.id
         JOIN financial_transactions t ON t.shop_id=l.shop_id AND t.id=l.transaction_id
         LEFT JOIN workers w ON w.shop_id=t.shop_id AND w.id=t.worker_id
         LEFT JOIN account_transfers x ON x.shop_id=t.shop_id AND x.id=t.source_id
         WHERE a.shop_id=? AND a.worker_id=? AND a.account_category='cash'
         ORDER BY t.created_at DESC,l.id DESC LIMIT 100''',
      [details.shopId, workerId],
    );
    return rows
        .map(
          (r) => WorkerLedgerEntry(
            date: r.read<String>('business_date'),
            description: r.read<String>('description'),
            type: r.read<String>('transaction_type'),
            sourceId: r.readNullable<String>('source_id'),
            canCorrect: r.read<int>('can_correct') == 1,
            worker: r.read<String>('actor'),
            counterpart: r.read<String>('counterpart'),
            runningBalance: r.read<int>('running_balance'),
            incoming: r.read<int>('debit_amount'),
            outgoing: r.read<int>('credit_amount'),
          ),
        )
        .toList();
  }

  Future<void> cancelWorkerSettlement(String transferId, String reason) async {
    final note = reason.trim();
    if (note.isEmpty) {
      throw const FormatException('Correction ki wajah likhein.');
    }
    final (details, actor) = await _actor();
    await guard.requireWrite(shopId: details.shopId);
    await db.transaction(() async {
      final transferRows = await _query(
        '''SELECT amount,status FROM account_transfers
           WHERE shop_id=? AND id=?''',
        [details.shopId, transferId],
      );
      if (transferRows.length != 1 ||
          transferRows.single.read<String>('status') != 'confirmed') {
        throw StateError(
          'Yeh settlement pehle hi correct ya cancel ho chuki hai.',
        );
      }
      final originals = await _query(
        '''SELECT id FROM financial_transactions
           WHERE shop_id=? AND source_id=? AND transaction_type='worker_settlement'
             AND reversal_of_id IS NULL''',
        [details.shopId, transferId],
      );
      if (originals.length != 1) {
        throw StateError('Original settlement ledger entry nahi mili.');
      }
      final originalId = originals.single.read<String>('id');
      final reversed = await _query(
        'SELECT id FROM financial_transactions WHERE shop_id=? AND reversal_of_id=?',
        [details.shopId, originalId],
      );
      if (reversed.isNotEmpty) {
        throw StateError('Yeh settlement pehle hi correct ho chuki hai.');
      }
      final entries = await _query(
        '''SELECT account_id,debit_amount,credit_amount
           FROM ledger_entries WHERE shop_id=? AND transaction_id=?''',
        [details.shopId, originalId],
      );
      if (entries.length != 2) {
        throw StateError('Settlement ledger check karein.');
      }
      final debit = entries.singleWhere((e) => e.read<int>('debit_amount') > 0);
      final credit = entries.singleWhere(
        (e) => e.read<int>('credit_amount') > 0,
      );
      final amount = transferRows.single.read<int>('amount');
      if (debit.read<int>('debit_amount') != amount ||
          credit.read<int>('credit_amount') != amount) {
        throw StateError('Settlement ki raqam ledger se match nahi karti.');
      }
      final now = DateTime.now().toUtc().toIso8601String();
      final operation = _uuid.v4();
      final reversal = await LedgerRepository(db).post(
        details,
        actor,
        now,
        operation,
        transferId,
        'worker_settlement_reversal',
        'Worker settlement correction',
        credit.read<String>('account_id'),
        debit.read<String>('account_id'),
        amount,
        reversalOf: originalId,
      );
      await db.customStatement(
        '''UPDATE account_transfers SET status='cancelled',updated_at=?,
           version=version+1 WHERE shop_id=? AND id=? AND status='confirmed' ''',
        [now, details.shopId, transferId],
      );
      await OperationRecorder(db).record(
        details,
        actor,
        now,
        operation,
        'cancel_worker_settlement',
        transferId,
        {'reason': note, 'ledger': reversal, 'status': 'cancelled'},
        before: {'amount': amount, 'status': 'confirmed'},
        reason: note,
      );
    });
  }

  Future<void> settleWorker({
    required String workerId,
    required String shopAccountId,
    required int amount,
    required bool payWorker,
    bool allowAdvance = false,
  }) async {
    if (amount <= 0 || amount > 99999999999) {
      throw const FormatException('Raqam sahi likhein.');
    }
    final (details, actor) = await _actor();
    await guard.requireWrite(shopId: details.shopId);
    await db.transaction(() async {
      final now = DateTime.now().toUtc().toIso8601String();
      final workerRows = await _query(
        '''SELECT w.name,a.id AS account_id,
             coalesce(sum(l.debit_amount-l.credit_amount),0) AS balance
           FROM workers w
           JOIN accounts a ON a.shop_id=w.shop_id AND a.worker_id=w.id
             AND a.account_category='cash'
           LEFT JOIN ledger_entries l ON l.shop_id=a.shop_id AND l.account_id=a.id
           WHERE w.shop_id=? AND w.id=?
           GROUP BY w.id,a.id''',
        [details.shopId, workerId],
      );
      if (workerRows.length != 1) {
        throw StateError('Worker ka cash account nahi mila.');
      }
      final worker = workerRows.single;
      final workerAccount = worker.read<String>('account_id');
      final balance = worker.read<int>('balance');
      final shopAccounts = await _query(
        '''SELECT a.id FROM accounts a
           LEFT JOIN workers w ON w.shop_id=a.shop_id AND w.id=a.worker_id
           WHERE a.shop_id=? AND a.id=? AND a.is_active=1
             AND (a.account_category IN ('bank','wallet')
               OR (a.account_category='cash' AND w.role='owner'))''',
        [details.shopId, shopAccountId],
      );
      if (shopAccounts.length != 1 || shopAccountId == workerAccount) {
        throw StateError('Shop ka payment account select karein.');
      }
      if (!payWorker && (balance <= 0 || amount > balance)) {
        throw StateError('Worker ke paas itni shop ki raqam mojood nahi.');
      }
      final amountOwed = balance < 0 ? -balance : 0;
      if (payWorker && amount > amountOwed && !allowAdvance) {
        throw StateError('Zyada payment advance hai. Pehle confirm karein.');
      }

      final transferId = _uuid.v4();
      final operation = _uuid.v4();
      final from = payWorker ? shopAccountId : workerAccount;
      final to = payWorker ? workerAccount : shopAccountId;
      final note = payWorker
          ? (amount > amountOwed
                ? 'Worker advance / settlement'
                : 'Worker settlement')
          : 'Worker ne shop ko paise wapas kiye';
      await db.customStatement(
        '''INSERT INTO account_transfers
          (id,shop_id,worker_id,device_id,business_date,from_account_id,
           to_account_id,amount,notes,created_at,updated_at)
          VALUES (?,?,?,?,?,?,?,?,?,?,?)''',
        [
          transferId,
          details.shopId,
          actor,
          details.deviceId,
          businessDate(now),
          from,
          to,
          amount,
          note,
          now,
          now,
        ],
      );
      final ledger = await LedgerRepository(db).post(
        details,
        actor,
        now,
        operation,
        transferId,
        'worker_settlement',
        note,
        to,
        from,
        amount,
      );
      await OperationRecorder(db).record(
        details,
        actor,
        now,
        operation,
        'worker_settlement',
        transferId,
        {
          'worker_id': workerId,
          'worker_account_id': workerAccount,
          'shop_account_id': shopAccountId,
          'direction': payWorker ? 'shop_to_worker' : 'worker_to_shop',
          'amount': amount,
          'advance': payWorker && amount > amountOwed,
          'balance_before': balance,
          'balance_after': balance + (payWorker ? amount : -amount),
          'ledger': ledger,
        },
        before: {'worker_balance': balance},
      );
    });
  }

  Future<List<ExpenseLineReport>> expenseDetails(
    String startDate,
    String endDate,
  ) async {
    if (DateTime.tryParse(startDate) == null ||
        DateTime.tryParse(endDate) == null ||
        startDate.compareTo(endDate) > 0) {
      throw const FormatException('Report ki tareekh check karein.');
    }
    final (details, _) = await _actor();
    final rows = await _query(
      '''WITH dates AS (SELECT ? AS shop, ? AS first_day, ? AS last_day)
         SELECT e.business_date,e.name,coalesce(c.name,'Other') AS category,
           e.amount,e.status,coalesce(e.notes,'') AS notes,
           CASE WHEN e.business_date>=d.first_day THEN e.amount ELSE 0 END AS accrued,
           coalesce(p.paid_period,0) AS paid,
           max(e.amount-coalesce(p.paid_total,0),0) AS pending
         FROM expenses e CROSS JOIN dates d
         LEFT JOIN expense_categories c ON c.shop_id=e.shop_id AND c.id=e.category_id
         LEFT JOIN (
           SELECT p.shop_id,p.expense_id,sum(p.amount) AS paid_total,
             sum(CASE WHEN p.business_date>=d.first_day THEN p.amount ELSE 0 END) AS paid_period
           FROM expense_payments p CROSS JOIN dates d
           WHERE p.shop_id=d.shop AND p.status='confirmed' AND p.business_date<=d.last_day
           GROUP BY p.shop_id,p.expense_id
         ) p ON p.shop_id=e.shop_id AND p.expense_id=e.id
         WHERE e.shop_id=d.shop AND e.business_date<=d.last_day
           AND (e.business_date>=d.first_day OR coalesce(p.paid_period,0)>0
                OR (e.status='confirmed' AND e.amount>coalesce(p.paid_total,0)))
         ORDER BY e.business_date DESC,e.created_at DESC''',
      [details.shopId, startDate, endDate],
    );
    return rows
        .map(
          (r) => ExpenseLineReport(
            date: r.read<String>('business_date'),
            name: r.read<String>('name'),
            category: r.read<String>('category'),
            amount: r.read<int>('amount'),
            paid: r.read<int>('paid'),
            accrued: r.read<int>('accrued'),
            outstanding: r.read<int>('pending'),
            cancelled: r.read<String>('status') == 'cancelled',
            notes: r.read<String>('notes'),
          ),
        )
        .toList();
  }

  Future<List<CorrectionReport>> _corrections(
    String shopId,
    String startDate,
    String endDate,
  ) async {
    final rows = await _query(
      '''SELECT date(datetime(a.created_at,'+5 hours')) AS business_date,
           a.action,a.entity_type,a.entity_id,coalesce(b.bill_number, acc.name, '') AS reference,coalesce(w.name,'') AS worker,
           coalesce(a.reason,'') AS reason
         FROM audit_history a
         LEFT JOIN bills b ON b.shop_id=a.shop_id AND b.id=a.entity_id AND a.action='correct_bill'
         LEFT JOIN account_adjustments adj ON adj.shop_id=a.shop_id AND adj.id=a.entity_id AND a.action='account_adjustment'
         LEFT JOIN accounts acc ON acc.shop_id=adj.shop_id AND acc.id=adj.account_id
         LEFT JOIN workers w ON w.shop_id=a.shop_id AND w.id=a.worker_id
         WHERE a.shop_id=?
           AND date(datetime(a.created_at,'+5 hours')) BETWEEN ? AND ?
           AND (lower(a.action) LIKE '%correct%'
             OR lower(a.action) LIKE 'edit_expense%'
             OR lower(a.action) LIKE '%adjust%'
             OR lower(a.action) LIKE '%cancel%'
             OR lower(a.action) LIKE '%closing%')
         ORDER BY a.created_at DESC LIMIT 100''',
      [shopId, startDate, endDate],
    );
    return rows
        .map(
          (r) => CorrectionReport(
            date: r.read<String>('business_date'),
            action: switch (r.read<String>('action')) {
              'correct_bill' => 'Bill correction',
              'cancel_transfer' => 'Transfer cancel',
              'account_adjustment' => 'Balance adjustment',
              'daily_closing' => 'Daily closing',
              final value => value.replaceAll('_', ' '),
            },
            entity: r.read<String>('reference'),
            worker: r.read<String>('worker'),
            reason: r.read<String>('reason'),
          ),
        )
        .toList();
  }

  Future<int> _sum(String sql, List<String> args) async {
    final rows = await _query(sql, args);
    return rows.single.read<int>('amount');
  }
}
