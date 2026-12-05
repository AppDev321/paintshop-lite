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
       coalesce(sum(CASE WHEN status='synced' AND coalesce(last_error,'')<>'RESOLVED_CLOUD' THEN 1 ELSE 0 END),0) AS synced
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
  final held = await db.customSelect(
    'SELECT count(*) AS total FROM sync_deferred_groups WHERE shop_id=?',
    variables: [Variable<String>(details.shopId)],
  ).getSingle();
  return SyncStatus(
    deferred: held.read<int>('total'),
    pending: row.read<int>('pending'),
    failed: row.read<int>('failed'),
    conflicts: row.read<int>('conflicts'),
    synced: row.read<int>('synced'),
    lastSyncedAt: state?.readNullable<String>('last_synced_at'),
  );
});

const autoSyncInterval = Duration(minutes: 5);

final nextAutoSyncProvider = NotifierProvider<NextAutoSync, DateTime?>(
  NextAutoSync.new,
);

class NextAutoSync extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  void update(DateTime? value) {
    if (state != value) state = value;
  }
}

final syncActivityProvider =
    NotifierProvider<SyncActivity, ({bool connected, bool running})>(
      SyncActivity.new,
    );

class SyncActivity extends Notifier<({bool connected, bool running})> {
  @override
  ({bool connected, bool running}) build() =>
      (connected: false, running: false);

  void connection(bool connected) {
    if (state.connected != connected) {
      state = (connected: connected, running: state.running);
    }
  }

  void syncing(bool running) {
    if (state.running != running) {
      state = (connected: state.connected, running: running);
    }
  }
}

class SyncStatus {
  const SyncStatus({
    required this.pending,
    required this.failed,
    required this.conflicts,
    required this.synced,
    required this.lastSyncedAt,
    this.deferred = 0,
  });
  final int pending;
  final int failed;
  final int conflicts;
  final int synced;
  final int deferred;
  final String? lastSyncedAt;
  int get attention => failed + conflicts;
}
