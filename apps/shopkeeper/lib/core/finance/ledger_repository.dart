import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../../features/activation/data/activation_storage.dart';

String businessDate(String utc) =>
    DateTime.parse(utc)
        .add(const Duration(hours: 5))
        .toIso8601String()
        .substring(0, 10);

class LedgerRepository {
  LedgerRepository(this.db);

  final AppDatabase db;
  static const _uuid = Uuid();

  Future<Map<String, Object?>> post(
    ActivationDetails d,
    String workerId,
    String now,
    String op,
    String source,
    String type,
    String description,
    String debit,
    String credit,
    int amount, {
    String? reversalOf,
    String? date,
    String? debitCustomerId,
    String? creditCustomerId,
    String? debitPainterId,
    String? creditPainterId,
  }) async {
    if (amount <= 0 || debit == credit) {
      throw StateError('Ghalat raqam ya account.');
    }
    final id = _uuid.v4();
    await db.customStatement(
      '''INSERT INTO financial_transactions
      (id,shop_id,worker_id,device_id,business_date,transaction_type,source_type,source_id,
      operation_id,description,reversal_of_id,created_at,updated_at)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)''',
      [
        id,
        d.shopId,
        workerId,
        d.deviceId,
        date ?? businessDate(now),
        type,
        type,
        source,
        op,
        description,
        reversalOf,
        now,
        now,
      ],
    );
    final entries = <Map<String, Object?>>[];
    for (final isDebit in [true, false]) {
      final entry = _uuid.v4();
      final account = isDebit ? debit : credit;
      final customer = isDebit ? debitCustomerId : creditCustomerId;
      final painter = isDebit ? debitPainterId : creditPainterId;
      final dr = isDebit ? amount : 0;
      final cr = isDebit ? 0 : amount;
      await db.customStatement(
        '''INSERT INTO ledger_entries
        (id,shop_id,transaction_id,account_id,customer_id,painter_id,debit_amount,credit_amount,created_at,updated_at)
        VALUES (?,?,?,?,?,?,?,?,?,?)''',
        [entry, d.shopId, id, account, customer, painter, dr, cr, now, now],
      );
      entries.add({
        'id': entry,
        'account_id': account,
        'customer_id': customer,
        'painter_id': painter,
        'debit_amount': dr,
        'credit_amount': cr,
      });
    }
    return {
      'id': id,
      'entries': entries,
      'business_date': date ?? businessDate(now),
      'reversal_of_id': reversalOf,
      'transaction_type': type,
    };
  }
}
