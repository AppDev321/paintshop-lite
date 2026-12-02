import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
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
  AccountsService(this.db, this.setup, this.guard);
  final AppDatabase db;
  final ShopSetupService setup;
  final LicenseWriteGuard guard;
  static const uuid = Uuid();

  static int parseMoney(String input) {
    final value = input.trim();
    if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(value)) {
      throw const FormatException('Sahi raqam likhein.');
    }
    final parts = value.split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
  }

  static String money(int value) {
    final amount = value.abs();
    return '${value < 0 ? '-' : ''}${amount ~/ 100}.${(amount % 100).toString().padLeft(2, '0')}';
  }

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

  Future<List<QueryRow>> list() async {
    final d = await setup.details();
    await _actor(d);
    return _query(
      '''SELECT a.id,a.name,a.account_category,a.worker_id,a.is_active,
      COALESCE(SUM(l.debit_amount-l.credit_amount),0) AS balance
      FROM accounts a LEFT JOIN ledger_entries l ON l.shop_id=a.shop_id AND l.account_id=a.id
      WHERE a.shop_id=? AND a.account_category<>'system'
      GROUP BY a.id ORDER BY a.is_active DESC,a.name COLLATE NOCASE''',
      [d.shopId],
    );
  }

  Future<List<QueryRow>> history(String id) async {
    final d = await setup.details();
    await _actor(d);
    return _query(
      '''SELECT t.id,t.description,t.business_date,t.created_at,
      l.debit_amount,l.credit_amount FROM ledger_entries l
      JOIN financial_transactions t ON t.shop_id=l.shop_id AND t.id=l.transaction_id
      WHERE l.shop_id=? AND l.account_id=? ORDER BY t.created_at DESC,l.id DESC LIMIT 100''',
      [d.shopId, id],
    );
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

  Future<void> _record(
    ActivationDetails d,
    QueryRow actor,
    String now,
    String op,
    String type,
    String entity,
    Map<String, Object?> payload, {
    Map<String, Object?>? before,
    String? reason,
  }) async {
    final encoded = jsonEncode(payload);
    await db.customStatement(
      '''INSERT INTO audit_history
      (id,shop_id,worker_id,device_id,entity_type,entity_id,action,before_data,after_data,reason,created_at,updated_at)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?)''',
      [
        uuid.v4(),
        d.shopId,
        actor.read<String>('id'),
        d.deviceId,
        type,
        entity,
        type,
        before == null ? null : jsonEncode(before),
        encoded,
        reason,
        now,
        now,
      ],
    );
    final shop = (await _query(
      'SELECT connectivity_mode FROM shops WHERE id=?',
      [d.shopId],
    )).single;
    if (shop.read<String>('connectivity_mode') == 'online_offline') {
      await db.customStatement(
        '''INSERT INTO sync_outbox
        (id,shop_id,operation_type,entity_id,payload,created_at) VALUES (?,?,?,?,?,?)''',
        [op, d.shopId, type, entity, encoded, now],
      );
    }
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
      final name = '${worker.read<String>('name')} Cash';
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
      await _insert(d, id, 'Malik Ki Gullak', 'personal', now);
      created.add({
        'id': id,
        'name': 'Malik Ki Gullak',
        'category': 'personal',
      });
    }
    if (created.isNotEmpty) {
      await _record(d, actor, now, op, 'initialize_accounts', d.shopId, {
        'accounts': created,
      });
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
    if (name.isEmpty ||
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
      payload['ledger'] = await _post(
        d,
        actor,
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
    await _record(d, actor, now, op, 'create_account', id, payload);
  });

  String _day(String now) =>
      DateTime.parse(now)
          .add(const Duration(hours: 5))
          .toIso8601String()
          .substring(0, 10);

  Future<Map<String, Object?>> _post(
    ActivationDetails d,
    QueryRow actor,
    String now,
    String op,
    String source,
    String type,
    String description,
    String debit,
    String credit,
    int amount,
  ) async {
    if (amount <= 0 || debit == credit) {
      throw StateError('Ghalat raqam ya account.');
    }
    final id = uuid.v4();
    await db.customStatement(
      '''INSERT INTO financial_transactions
      (id,shop_id,worker_id,device_id,business_date,transaction_type,source_type,source_id,
      operation_id,description,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)''',
      [
        id,
        d.shopId,
        actor.read<String>('id'),
        d.deviceId,
        _day(now),
        type,
        type,
        source,
        op,
        description,
        now,
        now,
      ],
    );
    final entries = <Map<String, Object?>>[];
    for (final isDebit in [true, false]) {
      final entry = uuid.v4();
      final account = isDebit ? debit : credit;
      final dr = isDebit ? amount : 0;
      final cr = isDebit ? 0 : amount;
      await db.customStatement(
        '''INSERT INTO ledger_entries
        (id,shop_id,transaction_id,account_id,debit_amount,credit_amount,created_at,updated_at)
        VALUES (?,?,?,?,?,?,?,?)''',
        [entry, d.shopId, id, account, dr, cr, now, now],
      );
      entries.add({
        'id': entry,
        'account_id': account,
        'debit_amount': dr,
        'credit_amount': cr,
      });
    }
    return {
      'id': id,
      'entries': entries,
      'business_date': _day(now),
      'transaction_type': type,
    };
  }

  Future<QueryRow> _account(ActivationDetails d, String id) async {
    final rows = await _query(
      '''SELECT a.id,a.name,a.account_category,a.is_active,a.version,
      COALESCE(SUM(l.debit_amount-l.credit_amount),0) AS balance
      FROM accounts a LEFT JOIN ledger_entries l ON l.shop_id=a.shop_id AND l.account_id=a.id
      WHERE a.shop_id=? AND a.id=? AND a.account_category<>'system' GROUP BY a.id''',
      [d.shopId, id],
    );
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
      throw StateError('Gullak ke liye malik ki raqam ka option use karein.');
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
        _day(now),
        from,
        to,
        amount,
        notes,
        now,
        now,
      ],
    );
    final ledger = await _post(
      d,
      actor,
      now,
      op,
      id,
      'account_transfer',
      'Raqam transfer',
      to,
      from,
      amount,
    );
    await _record(d, actor, now, op, 'account_transfer', id, {
      'from': from,
      'to': to,
      'amount': amount,
      'notes': notes,
      'ledger': ledger,
    });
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
    await _record(d, actor, now, op, 'deactivate_account', id, {
      'id': id,
      'is_active': false,
    });
  });

  Future<bool> isOwner() async {
    final details = await setup.details();
    final actor = await _actor(details);
    return actor.read<String>('role') == 'owner';
  }

  Future<void> rename(String id, String name) =>
      _mutate((details, actor, now, operation) async {
        if (actor.read<String>('role') != 'owner') {
          throw StateError('Sirf malik account edit kar sakta hai.');
        }
        final account = await _account(details, id);
        if (!['bank', 'wallet'].contains(
          account.read<String>('account_category'),
        )) {
          throw StateError('Is account ka naam edit nahi ho sakta.');
        }
        final newName = name.trim();
        if (newName.isEmpty || newName.length > 120) {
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
        await _record(
          details,
          actor,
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
    if (amount == 0 || amount.abs() > 99999999999 || reason.trim().isEmpty) {
      throw const FormatException('Raqam aur wajah zaroor likhein.');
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
        _day(now),
        accountId,
        amount,
        note,
        now,
        now,
      ],
    );
    final ledger = await _post(
      details,
      actor,
      now,
      operation,
      id,
      'account_adjustment',
      'Balance adjustment',
      amount > 0 ? accountId : adjustment,
      amount > 0 ? adjustment : accountId,
      amount.abs(),
    );
    await _record(
      details,
      actor,
      now,
      operation,
      'account_adjustment',
      id,
      {
        'account_id': accountId,
        'amount': amount,
        'reason': note,
        'ledger': ledger,
      },
      before: {'balance': balance},
      reason: note,
    );
  });

  Future<void> ownerFunds(
    String accountId,
    String type,
    int amount,
    String reason, {
    bool allowNegative = false,
  }) => _mutate((details, actor, now, operation) async {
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
    final sender = contribution
        ? await _account(details, personalId)
        : account;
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
        _day(now),
        accountId,
        type,
        amount,
        note.isEmpty ? null : note,
        now,
        now,
      ],
    );
    final ledger = await _post(
      details,
      actor,
      now,
      operation,
      id,
      'owner_transaction',
      contribution ? 'Malik ki lagayi raqam' : 'Malik ki nikali raqam',
      contribution ? accountId : personalId,
      contribution ? personalId : accountId,
      amount,
    );
    await _record(
      details,
      actor,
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
