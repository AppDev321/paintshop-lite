import 'dart:convert';

import 'package:drift/drift.dart';

import '../../features/activation/data/activation_storage.dart';
import 'app_database.dart';

class OperationRecorder {
  OperationRecorder(this.db);

  final AppDatabase db;

  static Future<void> recordOffline(
    AppDatabase db,
    String shopId,
    String deviceId,
    String operationId,
    String type,
    String entity,
    String payload,
    String timestamp,
  ) => db.customStatement(
    '''INSERT INTO audit_history
    (id,shop_id,device_id,entity_type,entity_id,action,after_data,reason,created_at,updated_at)
    VALUES (?,?,?,?,?,?,?,?,?,?)''',
    [operationId,shopId,deviceId,type,entity,type,payload,'offline_sync_journal',timestamp,timestamp],
  );

  Future<void> record(
    ActivationDetails d,
    String now,
    String op,
    String type,
    String entity,
    Map<String, Object?> payload, {
    Map<String, Object?>? before,
    String? reason,
  }) async {
    final encoded = jsonEncode(payload);
    final previous = before == null ? null : jsonEncode(before);
    await db.customStatement(
      '''INSERT INTO audit_history
      (id,shop_id,device_id,entity_type,entity_id,action,before_data,after_data,reason,created_at,updated_at)
      VALUES (?,?,?,?,?,?,?,?,?,?,?)''',
      [
        op,
        d.shopId,
        d.deviceId,
        type,
        entity,
        type,
        previous,
        encoded,
        reason,
        now,
        now,
      ],
    );
    final shop = await db
        .customSelect(
          'SELECT connectivity_mode FROM shops WHERE id = ?',
          variables: [Variable<String>(d.shopId)],
        )
        .getSingle();
    if (shop.read<String>('connectivity_mode') == 'online_offline') {
      await db.customStatement(
        '''INSERT INTO sync_outbox
        (id,shop_id,operation_type,entity_id,payload,created_at) VALUES (?,?,?,?,?,?)''',
        [op, d.shopId, type, entity, encoded, now],
      );
    }
  }
}
