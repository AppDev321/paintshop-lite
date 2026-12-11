import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

@DriftDatabase(include: {'tables/lite_schema.drift'})
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(
        executor ??
            driftDatabase(
              name: 'paint_shop_lite_v1',
              native: const DriftNativeOptions(shareAcrossIsolates: true),
            ),
      );

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createDeferredGroups();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) await _createDeferredGroups();
    },
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('CREATE INDEX IF NOT EXISTS lite_outbox_operation ON sync_outbox(shop_id,operation_type,entity_id,created_at)');
      await customStatement('CREATE INDEX IF NOT EXISTS lite_audit_device ON audit_history(shop_id,device_id,entity_type,entity_id,created_at)');
    },
  );

  Future<void> applyVerifiedShopMode({
    required String shopId,
    required String deviceId,
    required String authUserId,
    required String mode,
  }) => customStatement(
    '''UPDATE shops SET connectivity_mode=?
       WHERE id=? AND connectivity_mode<>?
         AND EXISTS (SELECT 1 FROM shop_devices d
           WHERE d.shop_id=shops.id AND d.id=? AND d.auth_user_id=?
             AND d.status='active')''',
    [mode, shopId, mode, deviceId, authUserId],
  );

  Future<void> _createDeferredGroups() => customStatement(
    '''CREATE TABLE IF NOT EXISTS sync_deferred_groups (
      shop_id TEXT NOT NULL REFERENCES shops(id),
      first_sequence INTEGER NOT NULL,
      last_sequence INTEGER NOT NULL,
      changes TEXT NOT NULL,
      PRIMARY KEY(shop_id,first_sequence)
    )''',
  );
}
