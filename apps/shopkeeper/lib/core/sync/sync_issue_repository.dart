import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/activation/data/shop_setup_service.dart';
import '../database/app_database.dart';
import '../database/database_provider.dart';

final syncIssueRepositoryProvider = Provider<SyncIssueRepository>(
  (ref) => SyncIssueRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
  ),
);

class SyncIssueRepository {
  SyncIssueRepository(this._database, this._setup);

  final AppDatabase _database;
  final ShopSetupService _setup;

  Future<List<Map<String, Object?>>> list({required int offset}) async {
    final details = await _setup.details();
    final rows = await _database
        .customSelect(
          "SELECT id,operation_type,entity_id,status,last_error,attempt_count,created_at "
          "FROM sync_outbox WHERE shop_id=? AND status IN ('failed','conflict') "
          'ORDER BY rowid LIMIT 30 OFFSET ?',
          variables: [Variable(details.shopId), Variable(offset)],
        )
        .get();
    return rows.map((row) => row.data).toList();
  }

  Future<void> makeRetryable(Object? id) async {
    final details = await _setup.details();
    await _database.customStatement(
      "UPDATE sync_outbox SET next_retry_at=NULL WHERE shop_id=? AND id=? AND status='failed'",
      [details.shopId, id],
    );
  }
}
