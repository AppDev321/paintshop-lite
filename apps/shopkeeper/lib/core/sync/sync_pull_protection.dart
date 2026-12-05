import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show compute;

import '../database/app_database.dart';

Map<String, dynamic> _decodeOperation(String raw) =>
    Map<String, dynamic>.from(jsonDecode(raw) as Map);

class PullScope {
  final writes = <String>{};
  final reads = <String>{};
  bool unknown = false;

  bool get empty => !unknown && writes.isEmpty && reads.isEmpty;

  void key(String type, Object? value, {bool read = false}) {
    if (value is String && value.isNotEmpty) {
      (read ? reads : writes).add('$type:$value');
    }
  }

  void merge(PullScope other) {
    writes.addAll(other.writes);
    reads.addAll(other.reads);
    unknown = unknown || other.unknown;
  }

  bool overlaps(PullScope other) =>
      (unknown && !other.empty) ||
      (other.unknown && !empty) ||
      writes.any((key) => other.writes.contains(key) || other.reads.contains(key)) ||
      reads.any(other.writes.contains);
}

class SyncPullProtection {
  SyncPullProtection(this._db, this.shop);

  final AppDatabase _db;
  final String shop;

  Future<Map<String, Object?>?> _row(String table, Object? id) async {
    if (id is! String || id.isEmpty) return null;
    final result = await _db.customSelect(
      'SELECT * FROM $table WHERE shop_id=? AND id=?',
      variables: [Variable(shop), Variable(id)],
    ).getSingleOrNull();
    return result?.data;
  }

  Future<void> _bill(PullScope scope, Object? id) async {
    if (id is! String || id.isEmpty) {
      scope.unknown = true;
      return;
    }
    scope.key('bill', id);
    final bill = await _row('bills', id);
    if (bill != null) scope.key('customer', bill['customer_id']);
    final commissions = await _db.customSelect(
      'SELECT painter_id FROM painter_commissions WHERE shop_id=? AND bill_id=?',
      variables: [Variable(shop), Variable(id)],
    ).get();
    for (final commission in commissions) {
      scope.key('painter', commission.data['painter_id']);
    }
  }

  void _person(PullScope scope, String type, Map<String, Object?>? row) {
    if (row == null) return;
    final phone = row['phone'];
    if (phone is String && phone.trim().isNotEmpty) {
      scope.key('$type-phone', phone.trim());
    }
    if (type == 'worker') {
      final name = row['name'];
      if (name is String && name.trim().isNotEmpty) {
        scope.key('worker-name', name.trim().toLowerCase());
      }
    }
  }

  void _catalogue(PullScope scope, Map<String, Object?> row, {bool read = false}) {
    for (final field in ['product_id','brand_id','category_id','unit_id','packing_unit_id']) {
      final type = field == 'packing_unit_id' ? 'unit_id' : field;
      scope.key(type, row[field], read: read);
    }
  }

  void _billPayload(PullScope scope, Map<String, dynamic> payload) {
    final bill = payload['bill'];
    if (bill is Map) {
      scope.key('customer', bill['customer_id']);
      scope.key('worker', bill['worker_id'], read: true);
    }
    final items = payload['items'];
    if (items is List) {
      for (final item in items) {
        if (item is Map) {
          scope.key('variant', item['product_variant_id'], read: true);
        } else {
          scope.unknown = true;
        }
      }
    }
    final commissions = payload['commissions'];
    if (commissions is List) {
      for (final commission in commissions) {
        if (commission is Map) {
          scope.key('painter', commission['painter_id']);
        } else {
          scope.unknown = true;
        }
      }
    }
  }

  Future<PullScope> pending({String? excludingOperationId}) async {
    final scope = PullScope();
    final rows = await _db.customSelect(
      "SELECT operation_type,entity_id,payload FROM sync_outbox WHERE shop_id=? AND status<>'synced' AND (? IS NULL OR id<>?) ORDER BY rowid LIMIT 501",
      variables: [Variable(shop), Variable<String>(excludingOperationId), Variable<String>(excludingOperationId)],
    ).get();
    if (rows.length > 500) {
      scope.unknown = true;
      return scope;
    }
    for (final row in rows) {
      final type = row.read<String>('operation_type');
      final id = row.read<String>('entity_id');
      final raw = row.read<String>('payload');
      Map<String, dynamic> payload;
      try {
        payload = raw.length <= 2048
            ? _decodeOperation(raw)
            : await compute(_decodeOperation, raw);
      } catch (_) {
        scope.unknown = true;
        continue;
      }
      switch (type) {
        case 'confirm_bill':
        case 'correct_bill':
        case 'cancel_bill':
          await _bill(scope, id);
          _billPayload(scope, payload);
          break;
        case 'create_return':
          final returned = await _row('returns', id);
          final header = payload['return'];
          scope.key('return', id);
          await _bill(scope, returned?['bill_id'] ?? (header is Map ? header['bill_id'] : null));
          break;
        case 'create_expense':
        case 'edit_expense':
          scope.key('expense', id);
          break;
        case 'create_customer':
        case 'edit_customer':
          scope.key('customer', id);
          _person(scope, 'customer', payload);
          _person(scope, 'customer', await _row('customers', id));
          break;
        case 'recover_customer':
        case 'add_previous_due':
          final table = type == 'recover_customer' ? 'customer_payments' : 'customer_previous_dues';
          scope.key(table, id);
          final local = await _row(table, id);
          final customer = payload['customer_id'] ?? local?['customer_id'];
          if (customer is! String) scope.unknown = true;
          scope.key('customer', customer);
          scope.key('bill', payload['source_bill_id'] ?? local?['source_bill_id']);
          break;
        case 'create_painter':
        case 'edit_painter':
          scope.key('painter', id);
          _person(scope, 'painter', payload);
          _person(scope, 'painter', await _row('painters', id));
          break;
        case 'pay_painter':
          scope.key('painter_payments', id);
          final local = await _row('painter_payments', id);
          final painter = payload['painter_id'] ?? local?['painter_id'];
          if (painter is! String) scope.unknown = true;
          scope.key('painter', painter);
          break;
        case 'create_worker':
        case 'edit_worker':
        case 'worker_status':
          scope.key('worker', id);
          _person(scope, 'worker', payload);
          _person(scope, 'worker', await _row('workers', id));
          break;
        case 'create_product':
        case 'edit_product':
          scope.key('variant', id);
          _catalogue(scope, payload);
          final local = await _row('product_variants', id);
          if (local != null) _catalogue(scope, local);
          if (payload['product_id'] is! String || payload['unit_id'] is! String) {
            scope.unknown = true;
          }
          break;
        default:
          scope.unknown = true;
      }
    }
    return scope;
  }

  Future<PullScope> group(List<Map<String, dynamic>> changes) async {
    final scope = PullScope();
    final billIds = <String>{};
    final deletes = <String>[];
    for (final change in changes) {
      final table = change['entity_type'];
      final id = change['entity_id'];
      final action = change['action'];
      if (table is! String || id is! String) {
        scope.unknown = true;
        continue;
      }
      if (action == 'delete' && table == 'bill_items') {
        deletes.add(id);
        continue;
      }
      final raw = change['row'];
      if (action != 'upsert' || raw is! Map || raw['shop_id'] != shop) {
        scope.unknown = true;
        continue;
      }
      final row = Map<String, Object?>.from(raw);
      void bill(Object? value) {
        if (value is String && value.isNotEmpty) {
          billIds.add(value);
        } else {
          scope.unknown = true;
        }
      }
      switch (table) {
        case 'bills':
          bill(id);
          scope.key('customer', row['customer_id']);
          scope.key('worker', row['worker_id'], read: true);
          break;
        case 'bill_items':
          bill(row['bill_id']);
          scope.key('variant', row['variant_id'], read: true);
          break;
        case 'bill_payments':
          bill(row['bill_id']);
          break;
        case 'returns':
        case 'refunds':
        case 'return_items':
          bill(row['bill_id']);
          scope.key('return', table == 'returns' ? id : row['return_id']);
          break;
        case 'customer_payments':
        case 'customer_previous_dues':
          scope.key(table, id);
          scope.key('customer', row['customer_id']);
          if (row['source_bill_id'] != null) bill(row['source_bill_id']);
          break;
        case 'painter_commissions':
          bill(row['bill_id']);
          scope.key('painter', row['painter_id']);
          break;
        case 'painter_payments':
          scope.key(table, id);
          scope.key('painter', row['painter_id']);
          break;
        case 'expenses':
          scope.key('expense', id);
          break;
        case 'customers':
          scope.key('customer', id);
          _person(scope, 'customer', row);
          _person(scope, 'customer', await _row(table, id));
          scope.key('customer', row['merged_into_id']);
          break;
        case 'painters':
          scope.key('painter', id);
          _person(scope, 'painter', row);
          _person(scope, 'painter', await _row(table, id));
          scope.key('painter', row['merged_into_id']);
          scope.key('customer', row['personal_customer_id'], read: true);
          break;
        case 'workers':
          scope.key('worker', id);
          _person(scope, 'worker', row);
          _person(scope, 'worker', await _row(table, id));
          break;
        case 'product_variants':
          scope.key('variant', id);
          _catalogue(scope, row, read: true);
          break;
        case 'products':
          scope.key('product_id', id);
          _catalogue(scope, row, read: true);
          break;
        case 'product_units':
          scope.key('unit_id', id);
          break;
        case 'product_brands':
          scope.key('brand_id', id);
          break;
        case 'product_categories':
          scope.key('category_id', id);
          break;
        case 'audit_history':
          if (row['entity_type'] == 'bill') bill(row['entity_id']);
          break;
        case 'shop_settings':
          scope.key('shop_settings', shop);
          break;
        default:
          scope.unknown = true;
      }
    }
    for (final id in deletes) {
      final item = await _row('bill_items', id);
      final parent = item?['bill_id'];
      if (parent is String) {
        billIds.add(parent);
      } else if (billIds.length != 1) {
        scope.unknown = true;
      }
    }
    for (final id in billIds) {
      await _bill(scope, id);
    }
    if (scope.empty) scope.unknown = true;
    return scope;
  }
}
