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
    },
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
