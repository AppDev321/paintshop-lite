import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart';

import '../database/database_provider.dart';
import '../../features/activation/data/shop_setup_service.dart';

final syncStatusProvider = FutureProvider.autoDispose<SyncStatus>((ref) async {
  final db = ref.watch(databaseProvider);
  final details = await ref.watch(shopSetupProvider).details();
  final row = await db
      .customSelect(
        '''SELECT
       coalesce(sum(CASE WHEN status IN ('pending','processing') THEN 1 ELSE 0 END),0) AS pending,
       coalesce(sum(CASE WHEN status='failed' THEN 1 ELSE 0 END),0) AS failed,
       coalesce(sum(CASE WHEN status='conflict' THEN 1 ELSE 0 END),0) AS conflicts,
       coalesce(sum(CASE WHEN status='synced' THEN 1 ELSE 0 END),0) AS synced
       FROM sync_outbox WHERE shop_id=?''',
        variables: [Variable<String>(details.shopId)],
      )
      .getSingle();
  final state = await db
      .customSelect(
        'SELECT last_synced_at FROM sync_state WHERE shop_id=?',
        variables: [Variable<String>(details.shopId)],
      )
      .getSingleOrNull();
  return SyncStatus(
    pending: row.read<int>('pending'),
    failed: row.read<int>('failed'),
    conflicts: row.read<int>('conflicts'),
    synced: row.read<int>('synced'),
    lastSyncedAt: state?.readNullable<String>('last_synced_at'),
  );
});

class SyncStatus {
  const SyncStatus({
    required this.pending,
    required this.failed,
    required this.conflicts,
    required this.synced,
    required this.lastSyncedAt,
  });
  final int pending;
  final int failed;
  final int conflicts;
  final int synced;
  final String? lastSyncedAt;
  int get attention => failed + conflicts;
}
