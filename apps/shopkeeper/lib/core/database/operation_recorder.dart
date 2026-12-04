import 'dart:convert';
import 'package:flutter/foundation.dart' show compute;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../features/activation/data/activation_storage.dart';
import 'app_database.dart';

String _encodeOperation(Map<String, Object?> row) => jsonEncode(row);

class OperationRecorder {
  OperationRecorder(this.db);

  final AppDatabase db;
  static const _uuid = Uuid();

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
    final encoded = await compute(_encodeOperation, payload);
    final previous = before == null
        ? null
        : await compute(_encodeOperation, before);
    await db.customStatement(
      '''INSERT INTO audit_history
      (id,shop_id,device_id,entity_type,entity_id,action,before_data,after_data,reason,created_at,updated_at)
      VALUES (?,?,?,?,?,?,?,?,?,?,?)''',
      [
        _uuid.v4(),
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
