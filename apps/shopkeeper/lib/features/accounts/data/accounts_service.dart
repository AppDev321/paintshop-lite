import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/database_provider.dart';
import '../../../core/database/operation_recorder.dart';
import '../../../core/finance/ledger_repository.dart';
import '../../../core/finance/account_balances.dart';
import '../models/account.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../subscription/data/license_write_guard.dart';

final accountsServiceProvider = Provider<AccountsService>((ref) {
  return AccountsService(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
    ref.watch(licenseWriteGuardProvider),
  );
});

class AccountsService {
  AccountsService(this.db, this.setup, this.guard)
    : _ledger = LedgerRepository(db),
      _recorder = OperationRecorder(db);

  final LedgerRepository _ledger;
  final OperationRecorder _recorder;
  final AppDatabase db;
  final ShopSetupService setup;
  final LicenseWriteGuard guard;
  static const uuid = Uuid();

  Future<List<QueryRow>> _query(String sql, List<String> args) => db
      .customSelect(
        sql,
        variables: args.map((v) => Variable<String>(v)).toList(),
      )
      .get();

  Future<QueryRow> _actor(ActivationDetails d) async {
    final rows = await _query(
      '''SELECT w.id, w.role FROM local_device_state s
      JOIN shop_devices d ON d.id=s.device_id
      JOIN workers w ON w.id=s.last_selected_worker_id AND w.shop_id=d.shop_id
      WHERE d.id=? AND d.shop_id=? AND d.auth_user_id=? AND d.status='active'
      AND w.status='active' ''',
      [d.deviceId, d.shopId, d.authUserId],
    );
    if (rows.length != 1) {
      throw StateError('Worker dobara select karein.');
    }
    return rows.single;
  }

  Future<List<Account>> list() async {
    final d = await setup.details();
    await _actor(d);
    final today = businessDate(DateTime.now().toUtc().toIso8601String());
    final rows = await AccountBalances(db).period(d.shopId, today, today);
    return rows
        .map(
          (row) => Account(
            id: row.read<String>('id'),
            name: row.read<String>('account_category') == 'personal'
                ? 'Malik ki Personal Raqam'
                : row.readNullable<String>('worker_role') == 'owner' &&
                      row.read<String>('account_category') == 'cash'
                ? 'Cash in Hand'
                : row.read<String>('name'),
            category: row.read<String>('account_category'),
            active: row.read<int>('is_active') == 1,
            balance: row.read<int>('balance'),
          ),
        )
        .toList();
  }

  Future<Map<String, AccountPeriod>> periods(String start, String end) async {
    final d = await setup.details();
    await _actor(d);
    final rows = await AccountBalances(db).period(d.shopId, start, end);
    return {
      for (final row in rows)
        row.read<String>('id'): AccountPeriod(
          row.read<int>('opening'),
          row.read<int>('incoming'),
          row.read<int>('outgoing'),
          row.read<int>('closing'),
        ),
    };
  }

  Future<List<String>> historyDays(
    String start,
    String end, {
    String before = '',
  }) async {
    final d = await setup.details();
    await _actor(d);
    final rows = await _query(
      '''SELECT business_date FROM (
        SELECT t.business_date FROM financial_transactions t
          JOIN ledger_entries l ON l.shop_id=t.shop_id AND l.transaction_id=t.id
          JOIN accounts a ON a.shop_id=l.shop_id AND a.id=l.account_id
          WHERE t.shop_id=? AND a.account_category<>'system'
        UNION
        SELECT business_date FROM daily_openings WHERE shop_id=?
        UNION
        SELECT business_date FROM daily_closings WHERE shop_id=?
      ) WHERE (?='' OR business_date>=?)
        AND (?='' OR business_date<=?)
        AND (?='' OR business_date<?)
      ORDER BY business_date DESC LIMIT 21''',
      [d.shopId, d.shopId, d.shopId, start, start, end, end, before, before],
    );
    return rows.map((row) => row.read<String>('business_date')).toList();
  }

  Future<AccountPeriod> period(String id, String start, String end) async {
    final rows = await periods(start, end);
    return rows[id] ?? const AccountPeriod(0, 0, 0, 0);
  }

  static const _movementGroup = """CASE
        WHEN t.transaction_type IN ('bill_sale','bill_payment','bill_sale_reversal') THEN 'sales'
        WHEN t.transaction_type LIKE 'expense_%' THEN 'expenses'
        WHEN t.transaction_type LIKE 'return_%' THEN 'returns'
        WHEN t.transaction_type LIKE 'customer_%' THEN 'customers'
        WHEN t.transaction_type LIKE 'painter_%' THEN 'painters'
        WHEN t.transaction_type LIKE '%transfer%' THEN 'transfers'
        WHEN t.transaction_type LIKE '%adjustment%' THEN 'adjustments'
        WHEN t.transaction_type IN ('account_opening','daily_opening_reconcile') THEN 'opening'
        WHEN t.transaction_type LIKE 'owner_%' THEN 'owner'
        ELSE 'other' END""";

  Future<List<AccountMovementGroup>> movementGroups(
    String id,
    String start,
    String end,
  ) async {
    final d = await setup.details();
    await _actor(d);
    final rows = await _query(
      '''SELECT $_movementGroup AS kind,
        sum(l.debit_amount) AS incoming, sum(l.credit_amount) AS outgoing,
        count(*) AS entry_count
        FROM ledger_entries l JOIN financial_transactions t
          ON t.shop_id=l.shop_id AND t.id=l.transaction_id
        WHERE l.shop_id=? AND l.account_id=?
          AND (?='' OR t.business_date>=?) AND (?='' OR t.business_date<=?)
          AND t.transaction_type<>'daily_opening_reconcile'
          AND NOT EXISTS (SELECT 1 FROM daily_openings o WHERE o.shop_id=l.shop_id AND o.account_id=l.account_id AND o.business_date=? AND t.business_date=o.business_date AND t.created_at<=o.created_at)
        GROUP BY kind ORDER BY kind''',
      [d.shopId, id, start, start, end, end, start],
    );
    return rows
        .map(
          (r) => AccountMovementGroup(
            r.read<String>('kind'),
            r.read<int>('incoming'),
            r.read<int>('outgoing'),
            r.read<int>('entry_count'),
          ),
        )
        .toList();
  }

  Future<List<AccountTransaction>> history(
    String id, {
    int offset = 0,
    String startDate = '',
    String endDate = '',
    String group = '',
  }) async {
    final d = await setup.details();
    await _actor(d);
    final rows = await _query(
      '''SELECT * FROM (SELECT $_movementGroup AS movement_group, t.id,t.description,t.business_date,t.created_at,
      l.id AS entry_id,t.transaction_type AS kind,t.source_id,
      coalesce(b.bill_number,rb.bill_number,'') AS sale_number,
      coalesce(nullif(b.customer_name,''),nullif(rb.customer_name,''),c.name,rc.name,p.name,'') AS person,
      coalesce(e.name,'') AS expense_name,coalesce(ec.name,'') AS category,
      coalesce(nullif(e.notes,''),nullif(r.reason,''),nullif(at.notes,''),nullif(aa.reason,''),t.notes,'') AS source_note,
      coalesce(e.amount,r.total_amount,(SELECT sum(bp.total_amount) FROM bill_purchases bp WHERE bp.shop_id=b.shop_id AND bp.bill_id=b.id)) AS source_total,
      l.debit_amount,l.credit_amount,
      coalesce(w.name,'') AS worker,
      coalesce((SELECT group_concat(a.name, ', ') FROM ledger_entries other JOIN accounts a ON a.shop_id=other.shop_id AND a.id=other.account_id WHERE other.shop_id=l.shop_id AND other.transaction_id=l.transaction_id AND other.account_id<>l.account_id AND a.account_category<>'system'),'') AS counterpart,
      coalesce((SELECT reason FROM audit_history h WHERE h.shop_id=t.shop_id AND h.entity_id=t.source_id AND h.reason IS NOT NULL ORDER BY h.created_at DESC LIMIT 1),'') AS reason,
      coalesce((SELECT o.actual_amount FROM daily_openings o WHERE o.shop_id=l.shop_id AND o.account_id=l.account_id AND o.business_date<=t.business_date AND (o.business_date<t.business_date OR o.created_at<t.created_at) ORDER BY o.business_date DESC LIMIT 1),0) +
      coalesce((SELECT sum(le.debit_amount-le.credit_amount) FROM ledger_entries le
        JOIN financial_transactions tx ON tx.shop_id=le.shop_id AND tx.id=le.transaction_id
        WHERE le.shop_id=l.shop_id AND le.account_id=l.account_id
        AND tx.transaction_type<>'daily_opening_reconcile'
        AND (tx.business_date<t.business_date OR (tx.business_date=t.business_date AND (tx.created_at<t.created_at OR (tx.created_at=t.created_at AND le.id<=l.id))))
        AND NOT EXISTS (SELECT 1 FROM daily_openings o WHERE o.shop_id=l.shop_id AND o.account_id=l.account_id
          AND (o.business_date<t.business_date OR (o.business_date=t.business_date AND o.created_at<t.created_at))
          AND (tx.business_date<o.business_date OR (tx.business_date=o.business_date AND tx.created_at<=o.created_at)))),0) AS running_balance
      FROM ledger_entries l
      JOIN financial_transactions t ON t.shop_id=l.shop_id AND t.id=l.transaction_id
      LEFT JOIN workers w ON w.shop_id=t.shop_id AND w.id=t.worker_id
      LEFT JOIN account_transfers at ON at.shop_id=t.shop_id AND at.id=t.source_id AND t.transaction_type LIKE '%transfer%'
      LEFT JOIN account_adjustments aa ON aa.shop_id=t.shop_id AND aa.id=t.source_id AND t.transaction_type LIKE '%adjustment%'
      LEFT JOIN bills b ON b.shop_id=t.shop_id AND b.id=t.source_id AND t.transaction_type IN ('bill_sale','bill_payment','bill_sale_reversal')
      LEFT JOIN expenses e ON e.shop_id=t.shop_id AND e.id=t.source_id AND t.transaction_type='expense_payment'
      LEFT JOIN expense_categories ec ON ec.shop_id=e.shop_id AND ec.id=e.category_id
      LEFT JOIN returns r ON r.shop_id=t.shop_id AND r.id=t.source_id AND t.transaction_type IN ('return_refund','return_refund_payment')
      LEFT JOIN bills rb ON rb.shop_id=r.shop_id AND rb.id=r.bill_id
      LEFT JOIN customers rc ON rc.shop_id=r.shop_id AND rc.id=r.customer_id
      LEFT JOIN customer_payments cp ON cp.shop_id=t.shop_id AND cp.id=t.source_id AND t.transaction_type LIKE 'customer_%'
      LEFT JOIN customers c ON c.shop_id=cp.shop_id AND c.id=cp.customer_id
      LEFT JOIN painter_payments pp ON pp.shop_id=t.shop_id AND pp.id=t.source_id AND t.transaction_type LIKE 'painter_%'
      LEFT JOIN painters p ON p.shop_id=pp.shop_id AND p.id=pp.painter_id
      WHERE l.shop_id=? AND l.account_id=?) AS history
      WHERE (?='' OR business_date>=?) AND (?='' OR business_date<=?)
      AND (?='' OR movement_group=?)
      AND kind<>'daily_opening_reconcile'
      AND NOT EXISTS (SELECT 1 FROM daily_openings o WHERE o.shop_id=? AND o.account_id=? AND o.business_date=? AND history.business_date=o.business_date AND history.created_at<=o.created_at)
      ORDER BY business_date DESC,created_at DESC,entry_id DESC LIMIT 30 OFFSET CAST(? AS INTEGER)''',
      [
        d.shopId,
        id,
        startDate,
        startDate,
        endDate,
        endDate,
        group,
        group,
        d.shopId,
        id,
        startDate,
        offset.toString(),
      ],
    );
    return rows
        .map(
          (row) => AccountTransaction(
            id: row.read<String>('id'),
            description: row.read<String>('description'),
            kind: row.read<String>('kind'),
            sourceId: row.readNullable<String>('source_id'),
            saleNumber: row.read<String>('sale_number'),
            person: row.read<String>('person'),
            expenseName: row.read<String>('expense_name'),
            categoryName: row.read<String>('category'),
            sourceNote: row.read<String>('source_note'),
            sourceTotal: row.readNullable<int>('source_total'),
            businessDate: row.read<String>('business_date'),
            createdAt: row.read<String>('created_at'),
            worker: row.read<String>('worker'),
            counterpart: row.read<String>('counterpart'),
            reason: row.read<String>('reason'),
            runningBalance: row.read<int>('running_balance'),
            amount:
                row.read<int>('debit_amount') - row.read<int>('credit_amount'),
          ),
        )
        .toList();
  }

  Future<void> _mutate(
    Future<void> Function(ActivationDetails, QueryRow, String, String) action,
  ) async {
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    await db.transaction(() async {
      final actor = await _actor(d);
      final now = DateTime.now().toUtc().toIso8601String();
      await action(d, actor, now, uuid.v4());
    });
  }

  Future<void> _insert(
    ActivationDetails d,
    String id,
    String name,
    String category,
    String now, {
    String? worker,
    String? code,
    String type = 'asset',
  }) => db.customStatement(
    '''INSERT INTO accounts
      (id,shop_id,name,account_type,account_category,worker_id,system_code,created_at,updated_at)
      VALUES (?,?,?,?,?,?,?,?,?)''',
    [id, d.shopId, name, type, category, worker, code, now, now],
  );

  Future<String> _system(ActivationDetails d, String code, String now) async {
    final rows = await _query(
      'SELECT id FROM accounts WHERE shop_id=? AND system_code=?',
      [d.shopId, code],
    );
    if (rows.isNotEmpty) {
      return rows.single.read<String>('id');
    }
    final id = uuid.v4();
    await _insert(d, id, code, 'system', now, code: code, type: 'equity');
    return id;
  }

  Future<void> ensureCashAccounts() async {
    final details = await setup.details();
    final missing = await _query(
      '''SELECT 1 FROM workers w WHERE w.shop_id = ? AND w.status = 'active'
         AND NOT EXISTS (SELECT 1 FROM accounts a WHERE a.shop_id = w.shop_id
           AND a.worker_id = w.id AND a.account_category = 'cash')
         UNION ALL
         SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM accounts
           WHERE shop_id = ? AND account_category = 'personal')
         LIMIT 1''',
      [details.shopId, details.shopId],
    );
    if (missing.isEmpty) {
      return;
    }
    try {
      await initializeCashAccounts();
    } on LicenseWriteDenied {
      // Expired shops can still view their existing accounts.
    }
  }

  Future<void> initializeCashAccounts() => _mutate((d, actor, now, op) async {
    final workers = await _query(
      '''SELECT w.id,w.name,w.role FROM workers w
      WHERE w.shop_id=? AND w.status='active' AND NOT EXISTS
      (SELECT 1 FROM accounts a WHERE a.shop_id=w.shop_id AND a.worker_id=w.id AND a.account_category='cash')''',
      [d.shopId],
    );
    final created = <Map<String, Object?>>[];
    for (final worker in workers) {
      final id = uuid.v4();
      final name = worker.read<String>('role') == 'owner'
          ? 'Cash in Hand'
          : '${worker.read<String>('name')} Cash';
      final workerId = worker.read<String>('id');
      await _insert(d, id, name, 'cash', now, worker: workerId);
      created.add({
        'id': id,
        'name': name,
        'worker_id': workerId,
        'category': 'cash',
      });
    }
    final personal = await _query(
      "SELECT id FROM accounts WHERE shop_id=? AND account_category='personal'",
      [d.shopId],
    );
    if (personal.isEmpty) {
      final id = uuid.v4();
      await _insert(d, id, 'Malik ki Personal Raqam', 'personal', now);
      created.add({
        'id': id,
        'name': 'Malik ki Personal Raqam',
        'category': 'personal',
      });
    }
    if (created.isNotEmpty) {
      await _recorder.record(
        d,
        actor.read<String>('id'),
        now,
        op,
        'initialize_accounts',
        d.shopId,
        {'accounts': created},
      );
    }
  });

  Future<void> add(String name, String category, int opening) => _mutate((
    d,
    actor,
    now,
    op,
  ) async {
    if (actor.read<String>('role') != 'owner') {
      throw StateError('Sirf malik account bana sakta hai.');
    }
    name = name.trim();
    if ([
          'shop drawer',
          'cash in hand',
          'malik ki personal raqam',
        ].contains(name.toLowerCase()) ||
        name.isEmpty ||
        name.length > 120 ||
        !['bank', 'wallet'].contains(category) ||
        opening < 0 ||
        opening > 99999999999) {
      throw const FormatException('Account ki maloomat sahi likhein.');
    }
    if ((await _query(
      'SELECT id FROM accounts WHERE shop_id=? AND lower(trim(name))=lower(?)',
      [d.shopId, name],
    )).isNotEmpty) {
      throw StateError('Yeh account pehle se mojood hai.');
    }
    final id = uuid.v4();
    await _insert(d, id, name, category, now);
    final payload = <String, Object?>{
      'id': id,
      'name': name,
      'category': category,
      'opening': opening,
    };
    if (opening > 0) {
      final equity = await _system(d, 'opening_equity', now);
      payload['ledger'] = await _ledger.post(
        d,
        actor.read<String>('id'),
        now,
        op,
        id,
        'account_opening',
        'Shuru ki raqam',
        id,
        equity,
        opening,
      );
    }
    await _recorder.record(
      d,
      actor.read<String>('id'),
      now,
      op,
      'create_account',
      id,
      payload,
    );
  });

  Future<QueryRow> _account(ActivationDetails d, String id) async {
    final today = businessDate(DateTime.now().toUtc().toIso8601String());
    final rows = (await AccountBalances(db).period(
      d.shopId,
      today,
      today,
    )).where((row) => row.read<String>('id') == id).toList();
    if (rows.length != 1 || rows.single.read<int>('is_active') != 1) {
      throw StateError('Account active nahi hai.');
    }
    return rows.single;
  }

  Future<void> transfer(
    String from,
    String to,
    int amount,
    String notes, {
    bool allowNegative = false,
  }) => _mutate((d, actor, now, op) async {
    if (from == to || amount <= 0 || amount > 99999999999) {
      throw const FormatException('Transfer sahi likhein.');
    }
    final sender = await _account(d, from);
    final receiver = await _account(d, to);
    if (sender.read<String>('account_category') == 'personal' ||
        receiver.read<String>('account_category') == 'personal') {
      throw StateError(
        'Malik ki Personal Raqam ke liye Owner Funds ka option use karein.',
      );
    }
    if (sender.read<int>('balance') < amount && !allowNegative) {
      throw StateError('Balance kam hai. Negative balance confirm karein.');
    }
    final id = uuid.v4();
    await db.customStatement(
      '''INSERT INTO account_transfers
        (id,shop_id,worker_id,device_id,business_date,from_account_id,to_account_id,amount,notes,created_at,updated_at)
        VALUES (?,?,?,?,?,?,?,?,?,?,?)''',
      [
        id,
        d.shopId,
        actor.read<String>('id'),
        d.deviceId,
        businessDate(now),
        from,
        to,
        amount,
        notes,
        now,
        now,
      ],
    );
    final ledger = await _ledger.post(
      d,
      actor.read<String>('id'),
      now,
      op,
      id,
      'account_transfer',
      'Raqam transfer',
      to,
      from,
      amount,
    );
    await _recorder.record(
      d,
      actor.read<String>('id'),
      now,
      op,
      'account_transfer',
      id,
      {
        'from': from,
        'to': to,
        'amount': amount,
        'notes': notes,
        'ledger': ledger,
      },
    );
  });

  Future<void> deactivate(String id) => _mutate((d, actor, now, op) async {
    if (actor.read<String>('role') != 'owner') {
      throw StateError('Sirf malik account band kar sakta hai.');
    }
    final account = await _account(d, id);
    if (![
          'bank',
          'wallet',
        ].contains(account.read<String>('account_category')) ||
        account.read<int>('balance') != 0) {
      throw StateError(
        'Sirf zero balance wala bank ya wallet band ho sakta hai.',
      );
    }
    await db.customStatement(
      'UPDATE accounts SET is_active=0,updated_at=?,version=version+1 WHERE shop_id=? AND id=?',
      [now, d.shopId, id],
    );
    await _recorder.record(
      d,
      actor.read<String>('id'),
      now,
      op,
      'deactivate_account',
      id,
      {
        'id': id,
        'is_active': false,
        'version': account.read<int>('version') + 1,
      },
    );
  });

  Future<void> removeUnused(String id) => _mutate((d, actor, now, op) async {
    if (actor.read<String>('role') != 'owner') {
      throw StateError('Sirf malik account hata sakta hai.');
    }
    final today = businessDate(DateTime.now().toUtc().toIso8601String());
    final rows = (await AccountBalances(db).period(
      d.shopId,
      today,
      today,
    )).where((row) => row.read<String>('id') == id).toList();
    if (rows.length != 1 ||
        ![
          'bank',
          'wallet',
        ].contains(rows.single.read<String>('account_category')) ||
        rows.single.read<int>('balance') != 0) {
      throw StateError(
        'Sirf zero balance wala bank ya wallet hata sakte hain.',
      );
    }
    await db.customStatement(
      'UPDATE accounts SET is_active=0,updated_at=?,version=version+1 WHERE shop_id=? AND id=?',
      [now, d.shopId, id],
    );
    await _recorder.record(
      d,
      actor.read<String>('id'),
      now,
      op,
      'archive_account',
      id,
      {
        'id': id,
        'is_active': false,
        'version': rows.single.read<int>('version') + 1,
      },
    );
  });

  Future<bool> isOwner() async {
    final details = await setup.details();
    final actor = await _actor(details);
    return actor.read<String>('role') == 'owner';
  }

  Future<void> rename(String id, String name) => _mutate((
    details,
    actor,
    now,
    operation,
  ) async {
    if (actor.read<String>('role') != 'owner') {
      throw StateError('Sirf malik account edit kar sakta hai.');
    }
    final account = await _account(details, id);
    if (![
      'bank',
      'wallet',
    ].contains(account.read<String>('account_category'))) {
      throw StateError('Is account ka naam edit nahi ho sakta.');
    }
    final newName = name.trim();
    if ([
          'shop drawer',
          'cash in hand',
          'malik ki personal raqam',
        ].contains(newName.toLowerCase()) ||
        newName.isEmpty ||
        newName.length > 120) {
      throw const FormatException('Account ka naam sahi likhein.');
    }
    final oldName = account.read<String>('name');
    if (oldName == newName) {
      return;
    }
    final duplicates = await _query(
      '''SELECT id FROM accounts WHERE shop_id = ? AND id <> ?
             AND lower(trim(name)) = lower(?)''',
      [details.shopId, id, newName],
    );
    if (duplicates.isNotEmpty) {
      throw StateError('Yeh account pehle se mojood hai.');
    }
    await db.customStatement(
      '''UPDATE accounts SET name = ?, updated_at = ?, version = version + 1
             WHERE shop_id = ? AND id = ?''',
      [newName, now, details.shopId, id],
    );
    await _recorder.record(
      details,
      actor.read<String>('id'),
      now,
      operation,
      'rename_account',
      id,
      {'id': id, 'name': newName, 'version': account.read<int>('version') + 1},
      before: {'name': oldName, 'version': account.read<int>('version')},
    );
  });

  Future<void> adjust(
    String accountId,
    int amount,
    String reason, {
    bool allowNegative = false,
  }) => _mutate((details, actor, now, operation) async {
    if (amount == 0 || amount.abs() > 99999999999) {
      throw const FormatException('Sahi raqam likhein.');
    }
    final account = await _account(details, accountId);
    final balance = account.read<int>('balance');
    if (amount < 0 && balance + amount < 0 && !allowNegative) {
      throw StateError('Balance kam hai. Negative balance confirm karein.');
    }
    final id = uuid.v4();
    final note = reason.trim();
    final adjustment = await _system(details, 'adjustment', now);
    await db.customStatement(
      '''INSERT INTO account_adjustments
         (id,shop_id,worker_id,device_id,business_date,account_id,amount,
          reason,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?)''',
      [
        id,
        details.shopId,
        actor.read<String>('id'),
        details.deviceId,
        businessDate(now),
        accountId,
        amount,
        note.isEmpty ? 'Wajah nahi di gayi' : note,
        now,
        now,
      ],
    );
    final ledger = await _ledger.post(
      details,
      actor.read<String>('id'),
      now,
      operation,
      id,
      'account_adjustment',
      'Balance adjustment',
      amount > 0 ? accountId : adjustment,
      amount > 0 ? adjustment : accountId,
      amount.abs(),
    );
    await _recorder.record(
      details,
      actor.read<String>('id'),
      now,
      operation,
      'account_adjustment',
      id,
      {
        'account_id': accountId,
        'amount': amount,
        'reason': note.isEmpty ? 'Wajah nahi di gayi' : note,
        'ledger': ledger,
      },
      before: {'balance': balance},
      reason: note.isEmpty ? null : note,
    );
  });

  Future<void> ownerFunds(
    String accountId,
    String type,
    int amount,
    String reason, {
    bool allowNegative = false,
  }) => _mutate((details, actor, now, operation) async {
    if (actor.read<String>('role') != 'owner') {
      throw StateError('Sirf malik apni raqam darj kar sakta hai.');
    }
    if (!['contribution', 'withdrawal'].contains(type) ||
        amount <= 0 ||
        amount > 99999999999) {
      throw const FormatException('Raqam sahi likhein.');
    }
    final account = await _account(details, accountId);
    if (account.read<String>('account_category') == 'personal') {
      throw StateError('Business account select karein.');
    }
    final personal = await _query(
      '''SELECT id FROM accounts WHERE shop_id = ?
         AND account_category = 'personal' AND is_active = 1''',
      [details.shopId],
    );
    if (personal.length != 1) {
      throw StateError('Pehle cash accounts tayyar karein.');
    }
    final personalId = personal.single.read<String>('id');
    final contribution = type == 'contribution';
    final sender = contribution ? await _account(details, personalId) : account;
    if (sender.read<int>('balance') < amount && !allowNegative) {
      throw StateError('Balance kam hai. Negative balance confirm karein.');
    }
    final id = uuid.v4();
    final note = reason.trim();
    await db.customStatement(
      '''INSERT INTO owner_transactions
         (id,shop_id,worker_id,device_id,business_date,account_id,
          transaction_type,amount,reason,created_at,updated_at)
         VALUES (?,?,?,?,?,?,?,?,?,?,?)''',
      [
        id,
        details.shopId,
        actor.read<String>('id'),
        details.deviceId,
        businessDate(now),
        accountId,
        type,
        amount,
        note.isEmpty ? null : note,
        now,
        now,
      ],
    );
    final ledger = await _ledger.post(
      details,
      actor.read<String>('id'),
      now,
      operation,
      id,
      'owner_transaction',
      contribution ? 'Owner Contribution' : 'Owner Withdrawal',
      contribution ? accountId : personalId,
      contribution ? personalId : accountId,
      amount,
    );
    await _recorder.record(
      details,
      actor.read<String>('id'),
      now,
      operation,
      'owner_transaction',
      id,
      {
        'account_id': accountId,
        'personal_account_id': personalId,
        'transaction_type': type,
        'amount': amount,
        'reason': note,
        'ledger': ledger,
      },
      reason: note.isEmpty ? null : note,
    );
  });
}
