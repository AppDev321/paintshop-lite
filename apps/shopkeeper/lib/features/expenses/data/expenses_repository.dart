import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/database_provider.dart';
import '../../../core/database/operation_recorder.dart';
import '../../../core/finance/ledger_repository.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../subscription/data/license_write_guard.dart';
import '../models/expense.dart';

final expensesRepositoryProvider = Provider<ExpensesRepository>(
  (ref) => ExpensesRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
    ref.watch(licenseWriteGuardProvider),
  ),
);

class ExpensesRepository {
  ExpensesRepository(this.db, this.setup, this.guard);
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

  Future<List<Expense>> list(
    String search, {
    int offset = 0,
    String? id,
    String startDate = '',
    String endDate = '',
  }) async {
    final d = await setup.details();
    await _actor(d);
    return _list(
      d,
      search,
      offset: offset,
      id: id,
      startDate: startDate,
      endDate: endDate,
    );
  }

  Future<List<Expense>> _list(
    ActivationDetails d,
    String search, {
    int offset = 0,
    String? id,
    String startDate = '',
    String endDate = '',
  }) async {
    final rows = await _query(
      '''SELECT e.*,coalesce(c.name,'') AS category,
        coalesce((SELECT sum(p.amount) FROM expense_payments p WHERE p.shop_id=e.shop_id AND p.expense_id=e.id AND p.status='confirmed'),0) AS paid
        FROM expenses e LEFT JOIN expense_categories c ON c.shop_id=e.shop_id AND c.id=e.category_id
        WHERE e.shop_id=? AND (?='' OR e.id=?) AND (instr(lower(e.name),?)>0 OR instr(e.business_date,?)>0 OR instr(lower(coalesce(c.name,'')),?)>0)
        AND (?='' OR e.business_date>=?) AND (?='' OR e.business_date<=?)
        ORDER BY e.business_date DESC,e.created_at DESC,e.id DESC LIMIT 40 OFFSET CAST(? AS INTEGER)''',
      [
        d.shopId,
        id ?? '',
        id ?? '',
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
    return rows
        .map(
          (r) => Expense(
            r.read<String>('id'),
            r.read<String>('name'),
            r.read<String>('business_date'),
            r.read<int>('amount'),
            r.read<int>('paid'),
            r.read<String>('status') == 'cancelled',
            r.read<String>('category'),
            r.readNullable<String>('notes') ?? '',
          ),
        )
        .toList();
  }

  Future<ExpenseHistory> history(String id) async {
    final d = await setup.details();
    await _actor(d);
    final expense = (await _list(d, '', id: id)).single;
    final payments = await _query(
      '''SELECT p.amount,p.business_date,p.created_at,a.name AS account,
      coalesce(w.name,'') AS worker FROM expense_payments p
      JOIN accounts a ON a.shop_id=p.shop_id AND a.id=p.account_id
      LEFT JOIN workers w ON w.shop_id=p.shop_id AND w.id=p.worker_id
      WHERE p.shop_id=? AND p.expense_id=? AND p.status='confirmed'
      ORDER BY p.business_date,p.created_at,p.id''',
      [d.shopId, id],
    );
    final edits = await _query(
      '''SELECT h.before_data,h.after_data,h.created_at,coalesce(w.name,'') AS worker
      FROM audit_history h LEFT JOIN workers w ON w.shop_id=h.shop_id AND w.id=h.worker_id
      WHERE h.shop_id=? AND h.entity_id=? AND h.action='edit_expense'
      ORDER BY h.created_at,h.id''',
      [d.shopId, id],
    );
    return ExpenseHistory(
      expense,
      payments
          .map(
            (r) => ExpensePayment(
              r.read<int>('amount'),
              r.read<String>('business_date'),
              r.read<String>('created_at'),
              r.read<String>('account'),
              r.read<String>('worker'),
            ),
          )
          .toList(),
      edits.map((r) {
        final before = jsonDecode(
          r.readNullable<String>('before_data') ?? '{}',
        ) as Map<String, dynamic>;
        final after = jsonDecode(
          r.readNullable<String>('after_data') ?? '{}',
        ) as Map<String, dynamic>;
        return ExpenseEdit(
          before['amount'] as int?,
          after['amount'] as int?,
          before['name'] as String? ?? '',
          after['name'] as String? ?? '',
          r.read<String>('created_at'),
          r.read<String>('worker'),
        );
      }).toList(),
    );
  }

  Future<ExpensePeriod> period(String start, String end) async {
    final d = await setup.details();
    await _actor(d);
    final row = (await _query(
      '''SELECT
      (SELECT coalesce(sum(amount),0) FROM expenses WHERE shop_id=? AND status='confirmed' AND business_date BETWEEN ? AND ?) AS total,
      (SELECT coalesce(sum(p.amount),0) FROM expense_payments p WHERE p.shop_id=? AND p.status='confirmed' AND p.business_date BETWEEN ? AND ?) AS paid,
      (SELECT coalesce(sum(p.amount),0) FROM expense_payments p JOIN expenses e ON e.shop_id=p.shop_id AND e.id=p.expense_id WHERE p.shop_id=? AND p.status='confirmed' AND p.business_date BETWEEN ? AND ? AND e.business_date<?) AS old_paid,
      (SELECT coalesce(sum(e.amount),0) FROM expenses e WHERE e.shop_id=? AND e.status='confirmed' AND e.business_date<=?) -
      (SELECT coalesce(sum(p.amount),0) FROM expense_payments p WHERE p.shop_id=? AND p.status='confirmed' AND p.business_date<=?) AS due''',
      [
        d.shopId,
        start,
        end,
        d.shopId,
        start,
        end,
        d.shopId,
        start,
        end,
        start,
        d.shopId,
        end,
        d.shopId,
        end,
      ],
    )).single;
    return ExpensePeriod(
      row.read<int>('total'),
      row.read<int>('paid'),
      row.read<int>('old_paid'),
      row.read<int>('due'),
    );
  }

  Future<List<Expense>> recentNames() async {
    final d = await setup.details();
    await _actor(d);
    final rows = await _query(
      '''SELECT e.*,coalesce(c.name,'') AS category FROM expenses e
      LEFT JOIN expense_categories c ON c.shop_id=e.shop_id AND c.id=e.category_id
      WHERE e.shop_id=? AND e.status='confirmed' AND e.id=(SELECT x.id FROM expenses x WHERE x.shop_id=e.shop_id AND x.status='confirmed' AND lower(trim(x.name))=lower(trim(e.name)) ORDER BY x.created_at DESC,x.id DESC LIMIT 1)
      ORDER BY e.created_at DESC LIMIT 12''',
      [d.shopId],
    );
    return rows
        .map(
          (r) => Expense(
            r.read<String>('id'),
            r.read<String>('name'),
            r.read<String>('business_date'),
            r.read<int>('amount'),
            0,
            false,
            r.read<String>('category'),
            '',
          ),
        )
        .toList();
  }

  Future<String?> _category(
    ActivationDetails d,
    String name,
    String now,
  ) async {
    if (name.trim().isEmpty) {
      return null;
    }
    final rows = await _query(
      'SELECT id FROM expense_categories WHERE shop_id=? AND lower(name)=lower(?) AND is_active=1',
      [d.shopId, name.trim()],
    );
    if (rows.isNotEmpty) {
      return rows.first.read<String>('id');
    }
    final id = _uuid.v4();
    await db.customStatement(
      'INSERT INTO expense_categories (id,shop_id,name,created_at,updated_at) VALUES (?,?,?,?,?)',
      [id, d.shopId, name.trim(), now, now],
    );
    return id;
  }

  Future<void> save(ExpenseInput input) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final date = DateTime.tryParse(input.date);
    if (input.name.trim().isEmpty ||
        input.amount <= 0 ||
        input.amount > 99999999999 ||
        input.paid < 0 ||
        input.paid > input.amount ||
        date == null ||
        date.toIso8601String().substring(0, 10) != input.date ||
        input.date.compareTo(businessDate(now)) > 0) {
      throw const FormatException('Naam, tareekh aur raqam check karein.');
    }
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    await db.transaction(() async {
      final actor = await _actor(d);
      final id = _uuid.v4(), op = _uuid.v4();
      final category = await _category(d, input.category, now);
      await db.customStatement(
        'INSERT INTO expenses (id,shop_id,worker_id,device_id,business_date,name,category_id,amount,notes,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        [
          id,
          d.shopId,
          actor,
          d.deviceId,
          input.date,
          input.name.trim(),
          category,
          input.amount,
          input.notes,
          now,
          now,
        ],
      );
      final expense = await _system(d, 'shop_expense', 'expense', now);
      final payable = await _system(d, 'expense_payable', 'liability', now);
      final entries = <Map<String, Object?>>[
        await LedgerRepository(db).post(
          d,
          actor,
          now,
          op,
          id,
          'expense',
          input.name,
          expense,
          payable,
          input.amount,
          date: input.date,
        ),
      ];
      if (input.paid > 0) {
        entries.add(
          await _pay(
            d,
            actor,
            now,
            op,
            id,
            input.account,
            input.paid,
            input.date,
            payable,
          ),
        );
      }
      await OperationRecorder(db)
          .record(d, actor, now, op, 'create_expense', id, {
            'name': input.name,
            'amount': input.amount,
            'paid': input.paid,
            'date': input.date,
            'category_id': category,
            'notes': input.notes,
            'ledger': entries,
          });
    });
  }

  Future<Map<String, Object?>> _pay(
    ActivationDetails d,
    String actor,
    String now,
    String op,
    String id,
    String? account,
    int amount,
    String date,
    String payable,
  ) async {
    if (account == null) {
      throw StateError('Payment account select karein.');
    }
    final rows = await _query(
      "SELECT id FROM accounts WHERE shop_id=? AND id=? AND is_active=1 AND account_category IN ('cash','bank','wallet')",
      [d.shopId, account],
    );
    if (rows.length != 1) {
      throw StateError('Payment account check karein.');
    }
    final payment = _uuid.v4();
    await db.customStatement(
      'INSERT INTO expense_payments (id,shop_id,worker_id,device_id,business_date,expense_id,account_id,amount,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
      [
        payment,
        d.shopId,
        actor,
        d.deviceId,
        date,
        id,
        account,
        amount,
        now,
        now,
      ],
    );
    final ledger = await LedgerRepository(db).post(
      d,
      actor,
      now,
      op,
      id,
      'expense_payment',
      'Kharcha payment',
      payable,
      account,
      amount,
      date: date,
    );
    return {
      'payment_id': payment,
      'account_id': account,
      'amount': amount,
      'ledger': ledger,
    };
  }

  Future<void> pay(String id, String account, int amount) async {
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    await db.transaction(() async {
      final actor = await _actor(d);
      final e = (await _list(d, '', id: id)).single;
      if (e.cancelled || amount <= 0 || amount > e.due) {
        throw StateError('Baqi raqam check karein.');
      }
      final now = DateTime.now().toUtc().toIso8601String(), op = _uuid.v4();
      final payable = await _system(d, 'expense_payable', 'liability', now);
      final payment = await _pay(
        d,
        actor,
        now,
        op,
        id,
        account,
        amount,
        businessDate(now),
        payable,
      );
      await OperationRecorder(db)
          .record(d, actor, now, op, 'pay_expense', id, payment);
    });
  }

  Future<void> cancel(String id) async {
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    await db.transaction(() async {
      final actor = await _actor(d);
      final e = (await _list(d, '', id: id)).single;
      if (!canCorrectExpense(e.date)) {
        throw StateError('Sirf aaj aur kal ka kharcha cancel ho sakta hai.');
      }
      if (e.cancelled || e.paid != 0) {
        throw StateError('Sirf unpaid kharcha cancel ho sakta hai.');
      }
      final now = DateTime.now().toUtc().toIso8601String(), op = _uuid.v4();
      final original = (await _query(
        "SELECT id FROM financial_transactions WHERE shop_id=? AND source_id=? AND transaction_type='expense' AND NOT EXISTS (SELECT 1 FROM financial_transactions rev WHERE rev.shop_id=financial_transactions.shop_id AND rev.reversal_of_id=financial_transactions.id)",
        [d.shopId, id],
      )).single.read<String>('id');
      final expense = await _system(d, 'shop_expense', 'expense', now);
      final payable = await _system(d, 'expense_payable', 'liability', now);
      final reversal = await LedgerRepository(db).post(
        d,
        actor,
        now,
        op,
        id,
        'expense_reversal',
        'Kharcha cancel',
        payable,
        expense,
        e.amount,
        reversalOf: original,
        date: e.date,
      );
      await db.customStatement(
        "UPDATE expenses SET status='cancelled',updated_at=?,version=version+1 WHERE shop_id=? AND id=?",
        [now, d.shopId, id],
      );
      await OperationRecorder(
        db,
      ).record(d, actor, now, op, 'cancel_expense', id, {'ledger': reversal});
    });
  }

  Future<void> edit(String id, ExpenseInput input) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final date = DateTime.tryParse(input.date);
    if (input.name.trim().isEmpty ||
        input.amount <= 0 ||
        input.amount > 99999999999 ||
        date == null ||
        date.toIso8601String().substring(0, 10) != input.date ||
        input.date.compareTo(businessDate(now)) > 0) {
      throw const FormatException('Naam, tareekh aur raqam check karein.');
    }
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    await db.transaction(() async {
      final actor = await _actor(d);
      final old = (await _list(d, '', id: id)).single;
      if (!canCorrectExpense(old.date)) {
        throw StateError('Sirf aaj aur kal ka kharcha edit ho sakta hai.');
      }
      if (old.cancelled || input.amount < old.paid) {
        throw StateError('Naya total paid raqam se kam nahi ho sakta.');
      }
      if (input.date != old.date) {
        throw StateError('Purane kharchay ki tareekh change nahi ho sakti.');
      }
      final op = _uuid.v4();
      final category = await _category(d, input.category, now);
      final entries = <Map<String, Object?>>[];
      if (old.amount != input.amount || old.date != input.date) {
        final original = (await _query(
          """SELECT t.id FROM financial_transactions t WHERE t.shop_id=? AND t.source_id=? AND t.transaction_type='expense'
          AND NOT EXISTS (SELECT 1 FROM financial_transactions r WHERE r.shop_id=t.shop_id AND r.reversal_of_id=t.id)""",
          [d.shopId, id],
        )).single.read<String>('id');
        final expense = await _system(d, 'shop_expense', 'expense', now);
        final payable = await _system(d, 'expense_payable', 'liability', now);
        final ledger = LedgerRepository(db);
        entries.add(
          await ledger.post(
            d,
            actor,
            now,
            op,
            id,
            'expense_reversal',
            'Kharcha correction',
            payable,
            expense,
            old.amount,
            reversalOf: original,
            date: old.date,
          ),
        );
        entries.add(
          await ledger.post(
            d,
            actor,
            now,
            op,
            id,
            'expense',
            input.name,
            expense,
            payable,
            input.amount,
            date: input.date,
          ),
        );
      }
      await db.customStatement(
        'UPDATE expenses SET name=?,business_date=?,category_id=?,amount=?,notes=?,updated_at=?,version=version+1 WHERE shop_id=? AND id=?',
        [
          input.name.trim(),
          input.date,
          category,
          input.amount,
          input.notes,
          now,
          d.shopId,
          id,
        ],
      );
      await OperationRecorder(db).record(
        d,
        actor,
        now,
        op,
        'edit_expense',
        id,
        {
          'name': input.name,
          'date': input.date,
          'amount': input.amount,
          'category_id': category,
          'notes': input.notes,
          'ledger': entries,
        },
        before: {
          'name': old.name,
          'date': old.date,
          'amount': old.amount,
          'category': old.category,
          'notes': old.notes,
        },
      );
    });
  }
}
