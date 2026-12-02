import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/database_provider.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../models/transfer_record.dart';

final transfersRepositoryProvider = Provider<TransfersRepository>((ref) {
  return TransfersRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
  );
});

class TransfersRepository {
  TransfersRepository(this._db, this._setup);

  final AppDatabase _db;
  final ShopSetupService _setup;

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

  Future<List<TransferRecord>> list({
    int offset = 0,
    String startDate = '',
    String endDate = '',
  }) async {
    final details = await _setup.details();
    await _actor(details);
    final rows = await _query(
      '''SELECT t.*, a.name AS from_name, b.name AS to_name
         FROM account_transfers t
         JOIN accounts a ON a.shop_id = t.shop_id AND a.id = t.from_account_id
         JOIN accounts b ON b.shop_id = t.shop_id AND b.id = t.to_account_id
         WHERE t.shop_id = ? AND (?='' OR t.business_date>=?) AND (?='' OR t.business_date<=?) ORDER BY t.created_at DESC, t.id DESC
         LIMIT 30 OFFSET ?''',
      [details.shopId, startDate, startDate, endDate, endDate, offset],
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
            notes: row.readNullable<String>('notes') ?? '',
            date: row.read<String>('business_date'),
            cancelled: row.read<String>('status') == 'cancelled',
            version: row.read<int>('version'),
          ),
        )
        .toList();
  }
}
