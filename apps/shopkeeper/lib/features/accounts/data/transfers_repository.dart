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
import '../models/transfer_record.dart';

final transfersRepositoryProvider = Provider<TransfersRepository>((ref) {
  return TransfersRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
    ref.watch(licenseWriteGuardProvider),
  );
});

class TransfersRepository {
  TransfersRepository(this._db, this._setup, this._guard)
    : _ledger = LedgerRepository(_db),
      _recorder = OperationRecorder(_db);

  final AppDatabase _db;
  final ShopSetupService _setup;
  final LicenseWriteGuard _guard;
  final LedgerRepository _ledger;
  final OperationRecorder _recorder;
  static const _uuid = Uuid();

  Future<List<QueryRow>> _query(String sql, List<Object> args) {
    return _db
        .customSelect(
          sql,
          variables: args
              .map(
                (value) => value is int
                    ? Variable<int>(value)
                    : Variable<String>(value as String),
              )
              .toList(),
        )
        .get();
  }

  Future<String> _actor(ActivationDetails details) async {
    final rows = await _query(
      '''SELECT w.id FROM local_device_state s
         JOIN shop_devices d ON d.id = s.device_id
         JOIN workers w ON w.id = s.last_selected_worker_id
           AND w.shop_id = d.shop_id
         WHERE d.id = ? AND d.shop_id = ? AND d.auth_user_id = ?
           AND d.status = 'active' AND w.status = 'active' ''',
      [details.deviceId, details.shopId, details.authUserId],
    );
    if (rows.length != 1) {
      throw StateError('Worker dobara select karein.');
    }
    return rows.single.read<String>('id');
  }

  Future<List<TransferRecord>> list({int offset = 0}) async {
    final details = await _setup.details();
    await _actor(details);
    final rows = await _query(
      '''SELECT t.*, a.name AS from_name, b.name AS to_name,
         COALESCE((SELECT SUM(l.credit_amount)
           FROM financial_transactions f JOIN ledger_entries l
             ON l.shop_id = f.shop_id AND l.transaction_id = f.id
           WHERE f.shop_id = t.shop_id AND f.source_id = t.id
             AND f.transaction_type = 'transfer_fee'
             AND NOT EXISTS (SELECT 1 FROM financial_transactions r
               WHERE r.shop_id = f.shop_id AND r.reversal_of_id = f.id)
         ), 0) AS fee
         FROM account_transfers t
         JOIN accounts a ON a.shop_id = t.shop_id AND a.id = t.from_account_id
         JOIN accounts b ON b.shop_id = t.shop_id AND b.id = t.to_account_id
         WHERE t.shop_id = ? ORDER BY t.created_at DESC, t.id DESC
         LIMIT 30 OFFSET ?''',
      [details.shopId, offset],
    );
    return rows
        .map(
          (row) => TransferRecord(
            id: row.read<String>('id'),
            from: row.read<String>('from_account_id'),
            to: row.read<String>('to_account_id'),
            fromName: row.read<String>('from_name'),
            toName: row.read<String>('to_name'),
            amount: row.read<int>('amount'),
            fee: row.read<int>('fee'),
            notes: row.readNullable<String>('notes') ?? '',
            date: row.read<String>('business_date'),
            cancelled: row.read<String>('status') == 'cancelled',
            version: row.read<int>('version'),
          ),
        )
        .toList();
  }

  Future<QueryRow> _account(ActivationDetails details, String id) async {
    final rows = await _query(
      '''SELECT a.is_active, a.account_category,
         COALESCE(SUM(l.debit_amount-l.credit_amount),0) AS balance
         FROM accounts a LEFT JOIN ledger_entries l
           ON l.shop_id = a.shop_id AND l.account_id = a.id
         WHERE a.shop_id = ? AND a.id = ? GROUP BY a.id''',
      [details.shopId, id],
    );
    if (rows.length != 1 ||
        ![
          'cash',
          'bank',
          'wallet',
        ].contains(rows.single.read<String>('account_category'))) {
      throw StateError('Sahi business account select karein.');
    }
    return rows.single;
  }

  Future<String> _feeAccount(ActivationDetails details, String now) async {
    final rows = await _query(
      "SELECT id FROM accounts WHERE shop_id = ? AND system_code = 'transfer_fee'",
      [details.shopId],
    );
    if (rows.isNotEmpty) {
      return rows.single.read<String>('id');
    }
    final id = _uuid.v4();
    await _db.customStatement(
      '''INSERT INTO accounts
         (id,shop_id,name,account_type,account_category,system_code,
          created_at,updated_at)
         VALUES (?,?,'Transfer fees','expense','system','transfer_fee',?,?)''',
      [id, details.shopId, now, now],
    );
    return id;
  }

  Future<void> save(TransferInput input, {TransferRecord? previous}) =>
      _change(input: input, previous: previous);

  Future<void> cancel(TransferRecord previous, {required bool allowNegative}) =>
      _change(previous: previous, allowNegative: allowNegative);

  Future<void> _change({
    TransferInput? input,
    TransferRecord? previous,
    bool allowNegative = false,
  }) async {
    if (input == null && previous == null) {
      throw StateError('Transfer select karein.');
    }
    if (input != null &&
        (input.from == input.to ||
            input.amount <= 0 ||
            input.amount > 99999999999 ||
            input.fee < 0 ||
            input.fee > 99999999999)) {
      throw const FormatException('Transfer ki raqam sahi likhein.');
    }
    final details = await _setup.details();
    await _guard.requireWrite(shopId: details.shopId);
    await _db.transaction(() async {
      final actor = await _actor(details);
      final now = DateTime.now().toUtc().toIso8601String();
      final operation = _uuid.v4();
      final id = previous?.id ?? _uuid.v4();
      final changes = <String, int>{};
      final postings = <Map<String, Object?>>[];
      Map<String, Object?>? before;
      var date = businessDate(now);
      if (previous != null) {
        final rows = await _query(
          'SELECT * FROM account_transfers WHERE shop_id = ? AND id = ?',
          [details.shopId, id],
        );
        if (rows.length != 1 ||
            rows.single.read<String>('status') != 'confirmed' ||
            rows.single.read<int>('version') != previous.version) {
          throw StateError('Transfer change ho chuka hai. Dobara load karein.');
        }
        final old = rows.single;
        date = old.read<String>('business_date');
        final oldFrom = old.read<String>('from_account_id');
        final oldTo = old.read<String>('to_account_id');
        final oldAmount = old.read<int>('amount');
        final original = await _query(
          '''SELECT f.id, f.transaction_type, l.account_id, l.debit_amount,
             l.credit_amount FROM financial_transactions f
             JOIN ledger_entries l ON l.shop_id = f.shop_id
               AND l.transaction_id = f.id
             WHERE f.shop_id = ? AND f.source_id = ?
               AND f.transaction_type IN ('account_transfer','transfer_fee')
               AND NOT EXISTS (SELECT 1 FROM financial_transactions r
                 WHERE r.shop_id = f.shop_id AND r.reversal_of_id = f.id)''',
          [details.shopId, id],
        );
        final groups = <String, List<QueryRow>>{};
        for (final row in original) {
          groups.putIfAbsent(row.read<String>('id'), () => []).add(row);
        }
        var fee = 0;
        var transferCount = 0;
        for (final entry in groups.entries) {
          final rows = entry.value;
          final debits = rows.where((r) => r.read<int>('debit_amount') > 0);
          final credits = rows.where((r) => r.read<int>('credit_amount') > 0);
          if (rows.length != 2 ||
              debits.length != 1 ||
              credits.length != 1 ||
              debits.single.read<int>('debit_amount') !=
                  credits.single.read<int>('credit_amount')) {
            throw StateError('Purana ledger verify nahi hua.');
          }
          final debit = debits.single.read<String>('account_id');
          final credit = credits.single.read<String>('account_id');
          final amount = debits.single.read<int>('debit_amount');
          final type = rows.first.read<String>('transaction_type');
          if (type == 'account_transfer') {
            if (debit != oldTo || credit != oldFrom || amount != oldAmount) {
              throw StateError('Purana transfer verify nahi hua.');
            }
            transferCount++;
          } else {
            if (credit != oldFrom) {
              throw StateError('Purani fee verify nahi hui.');
            }
            fee += amount;
          }
          postings.add(
            await _ledger.post(
              details,
              actor,
              now,
              operation,
              id,
              '${type}_reversal',
              'Purana transfer reverse',
              credit,
              debit,
              amount,
              reversalOf: entry.key,
              date: date,
            ),
          );
        }
        if (transferCount != 1) {
          throw StateError('Purana transfer ledger nahi mila.');
        }
        // Balances queried below already include these reversals.
        changes[oldFrom] = 0;
        changes[oldTo] = 0;
        before = {
          'from': oldFrom,
          'to': oldTo,
          'amount': oldAmount,
          'fee': fee,
          'notes': old.readNullable<String>('notes'),
          'version': previous.version,
        };
      }
      if (input != null) {
        final sender = await _account(details, input.from);
        final receiver = await _account(details, input.to);
        if (sender.read<int>('is_active') != 1 ||
            receiver.read<int>('is_active') != 1) {
          throw StateError('Account active nahi hai.');
        }
        changes[input.from] = -(input.amount + input.fee);
        changes[input.to] = input.amount;
      }
      for (final change in changes.entries) {
        final account = await _account(details, change.key);
        final balance = account.read<int>('balance') + change.value;
        if (account.read<int>('is_active') != 1 && balance != 0) {
          throw StateError('Band account pehle active karein.');
        }
        if (balance < 0 && !(input?.allowNegative ?? allowNegative)) {
          throw StateError('Balance kam hai. Negative balance confirm karein.');
        }
      }
      if (input == null) {
        await _db.customStatement(
          '''UPDATE account_transfers SET status = 'cancelled',
             updated_at = ?, version = version + 1
             WHERE shop_id = ? AND id = ?''',
          [now, details.shopId, id],
        );
      } else {
        if (previous == null) {
          await _db.customStatement(
            '''INSERT INTO account_transfers
               (id,shop_id,worker_id,device_id,business_date,from_account_id,
                to_account_id,amount,notes,created_at,updated_at)
               VALUES (?,?,?,?,?,?,?,?,?,?,?)''',
            [
              id,
              details.shopId,
              actor,
              details.deviceId,
              date,
              input.from,
              input.to,
              input.amount,
              input.notes,
              now,
              now,
            ],
          );
        } else {
          await _db.customStatement(
            '''UPDATE account_transfers SET from_account_id = ?,
               to_account_id = ?, amount = ?, notes = ?, updated_at = ?,
               version = version + 1 WHERE shop_id = ? AND id = ?''',
            [
              input.from,
              input.to,
              input.amount,
              input.notes,
              now,
              details.shopId,
              id,
            ],
          );
        }
        postings.add(
          await _ledger.post(
            details,
            actor,
            now,
            operation,
            id,
            'account_transfer',
            'Raqam transfer',
            input.to,
            input.from,
            input.amount,
            date: date,
          ),
        );
        if (input.fee > 0) {
          final expense = await _feeAccount(details, now);
          postings.add(
            await _ledger.post(
              details,
              actor,
              now,
              operation,
              id,
              'transfer_fee',
              'Transfer fee',
              expense,
              input.from,
              input.fee,
              date: date,
            ),
          );
        }
      }
      await _recorder.record(
        details,
        actor,
        now,
        operation,
        input == null
            ? 'cancel_transfer'
            : previous == null
            ? 'account_transfer'
            : 'edit_transfer',
        id,
        {
          'status': input == null ? 'cancelled' : 'confirmed',
          'from': input?.from,
          'to': input?.to,
          'amount': input?.amount,
          'fee': input?.fee,
          'notes': input?.notes,
          'business_date': date,
          'version': (previous?.version ?? 0) + 1,
          'ledger': postings,
        },
        before: before,
      );
    });
  }
}
