import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/widgets/history_day_summary.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../billing/models/lite_payment.dart';
import '../../subscription/data/license_write_guard.dart';
import '../models/lite_expense.dart';

class LiteExpensesRepository {
  LiteExpensesRepository(this._db, this._setup, this._guard);

  final AppDatabase _db;
  final ShopSetupService _setup;
  final LicenseWriteGuard _guard;
  static const _uuid = Uuid();

  static const _historyRows = '''SELECT id,description,business_date,created_at,amount,payment_method,version,status
         FROM expenses WHERE shop_id=?1
         AND (instr(lower(description),?2)>0 OR instr(business_date,?2)>0)
         AND business_date>=coalesce(nullif(?3,''),'0000-01-01') AND business_date<=coalesce(nullif(?4,''),'9999-12-31')''';

  Future<HistoryDaySummary> historyPeriod({
    String search = '',
    String startDate = '',
    String endDate = '',
  }) async {
    final d = await _setup.details();
    final row = await _db.customSelect(
      '''SELECT count(*) AS entry_count,
          coalesce(sum(CASE WHEN status='confirmed' THEN amount ELSE 0 END),0) AS total,
          coalesce(sum(CASE WHEN status='confirmed' AND payment_method='cash' THEN amount ELSE 0 END),0) AS secondary,
          coalesce(sum(CASE WHEN status='confirmed' AND payment_method='online' THEN amount ELSE 0 END),0) AS online
        FROM ($_historyRows)
''',
      variables: [Variable(d.shopId), Variable(search.trim().toLowerCase()), Variable(startDate), Variable(endDate)],
    ).getSingle();
    return HistoryDaySummary(
      date: '',
      count: row.read<int>('entry_count'),
      total: row.read<int>('total'),
      secondary: row.read<int>('secondary'),
      extraAmount: row.read<int>('online'),
    );
  }

  Future<List<HistoryDaySummary>> historyDays({
    String search = '',
    String startDate = '',
    String endDate = '',
    String? before,
  }) async {
    final d = await _setup.details();
    final rows = await _db.customSelect(
      '''SELECT business_date, count(*) AS entry_count,
          coalesce(sum(CASE WHEN status='confirmed' THEN amount ELSE 0 END),0) AS total,
          coalesce(sum(CASE WHEN status='confirmed' AND payment_method='cash' THEN amount ELSE 0 END),0) AS secondary,
          coalesce(sum(CASE WHEN status='confirmed' AND payment_method='online' THEN amount ELSE 0 END),0) AS online
        FROM ($_historyRows)
        WHERE business_date<coalesce(nullif(?5,''),'9999-12-31')
        GROUP BY business_date ORDER BY business_date DESC LIMIT 31''',
      variables: [Variable(d.shopId), Variable(search.trim().toLowerCase()), Variable(startDate), Variable(endDate), Variable(before ?? '')],
    ).get();
    return rows.map((row) => HistoryDaySummary(
      date: row.read<String>('business_date'),
      count: row.read<int>('entry_count'),
      total: row.read<int>('total'),
      secondary: row.read<int>('secondary'),
      extraAmount: row.read<int>('online'),
    )).toList(growable: false);
  }

  Future<List<LiteExpense>> list({
    String search = '',
    String startDate = '',
    String endDate = '',
    int offset = 0,
    int limit = 40,
  }) async {
    final d = await _setup.details();
    final term = search.trim().toLowerCase();
    final rows = await _db
        .customSelect(
          '''$_historyRows
         ORDER BY business_date DESC,created_at DESC,id DESC LIMIT ?6 OFFSET ?5''',
          variables: [
            Variable(d.shopId),
            Variable(term),
            Variable(startDate),
            Variable(endDate),
            Variable(offset < 0 ? 0 : offset),
            Variable(limit.clamp(1, 41).toInt()),
          ],
        )
        .get();
    return rows.map(_expense).toList();
  }

  LiteExpense _expense(QueryRow row) => LiteExpense(
    id: row.read<String>('id'),
    description: row.read<String>('description'),
    date: row.read<String>('business_date'),
    createdAt: row.read<String>('created_at'),
    amount: row.read<int>('amount'),
    method: PaymentMethod.values.byName(row.read<String>('payment_method')),
    version: row.read<int>('version'),
    cancelled: row.read<String>('status') == 'cancelled',
  );

  Future<LiteExpensePeriod> period(String start, String end) async {
    final d = await _setup.details();
    final row = await _db
        .customSelect(
          '''SELECT coalesce(sum(CASE WHEN payment_method='cash' THEN amount ELSE 0 END),0) AS cash,
                coalesce(sum(CASE WHEN payment_method='online' THEN amount ELSE 0 END),0) AS online
         FROM expenses WHERE shop_id=? AND status='confirmed' AND business_date BETWEEN ? AND ?''',
          variables: [Variable(d.shopId), Variable(start), Variable(end)],
        )
        .getSingle();
    return LiteExpensePeriod(row.read<int>('cash'), row.read<int>('online'));
  }

  Future<String> save({
    required String description,
    required int amount,
    required String date,
    PaymentMethod method = PaymentMethod.cash,
  }) async {
    final now = DateTime.now().toUtc();
    final today = now
        .add(const Duration(hours: 5))
        .toIso8601String()
        .substring(0, 10);
    final parsed = DateTime.tryParse(date);
    description = description.trim();
    if (description.isEmpty ||
        description.length > 300 ||
        amount <= 0 ||
        amount > 99999999999 ||
        parsed == null ||
        parsed.toIso8601String().substring(0, 10) != date ||
        date.length != 10 ||
        date.compareTo(today) > 0) {
      throw const FormatException('Kharcha, tareekh aur raqam check karein.');
    }
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    final timestamp = now.toIso8601String();
    return _db.transaction(() async {
      final online = await _online(d);
      final id = _uuid.v4();
      final row = <String, Object?>{
        'id': id,
        'shop_id': d.shopId,
        'device_id': d.deviceId,
        'description': description,
        'amount': amount,
        'business_date': date,
        'payment_method': method.name,
        'created_at': timestamp,
        'updated_at': timestamp,
      };
      await _insert('expenses', row);
      if (online) await _enqueue(d, 'create_expense', id, row, timestamp);
      return id;
    });
  }

  Future<void> editDescription(
    String id,
    int version,
    String description,
  ) async {
    description = description.trim();
    if (description.isEmpty || description.length > 300) {
      throw const FormatException('Kharcha ki tafseel likhein.');
    }
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    final now = DateTime.now().toUtc().toIso8601String();
    await _db.transaction(() async {
      final online = await _online(d);
      final current = await _db
          .customSelect(
            "SELECT description,version FROM expenses WHERE shop_id=? AND id=? AND status='confirmed'",
            variables: [Variable(d.shopId), Variable(id)],
          )
          .getSingleOrNull();
      if (current == null || current.read<int>('version') != version) {
        throw StateError('Kharcha dobara load karein.');
      }
      final old = current.read<String>('description');
      if (old == description) return;
      await _db.customStatement(
        'UPDATE expenses SET description=?,updated_at=?,version=version+1 WHERE shop_id=? AND id=? AND version=?',
        [description, now, d.shopId, id, version],
      );
      final auditId = _uuid.v4();
      final changes = <String, Object?>{
        'description': description,
        'version': version + 1,
        'updated_at': now,
      };
      await _insert('audit_history', {
        'id': auditId,
        'shop_id': d.shopId,
        'device_id': d.deviceId,
        'entity_type': 'expense',
        'entity_id': id,
        'action': 'edit_expense',
        'before_data': jsonEncode({'description': old, 'version': version}),
        'after_data': jsonEncode(changes),
        'created_at': now,
        'updated_at': now,
      });
      if (online) {
        await _enqueue(d, 'edit_expense', id, {
          'expense_id': id,
          'expected_version': version,
          'changes': changes,
          'audit_id': auditId,
        }, now);
      }
    });
  }

  Future<bool> _online(ActivationDetails d) async {
    final row = await _db
        .customSelect(
          '''SELECT s.connectivity_mode FROM shops s JOIN shop_devices d ON d.shop_id=s.id
         WHERE s.id=? AND d.id=? AND d.auth_user_id=? AND s.status='active' AND d.status='active' ''',
          variables: [
            Variable(d.shopId),
            Variable(d.deviceId),
            Variable(d.authUserId),
          ],
        )
        .getSingleOrNull();
    if (row == null) throw StateError('Shop ya device verify nahi hui.');
    return row.read<String>('connectivity_mode') == 'online_offline';
  }

  Future<void> _enqueue(
    ActivationDetails d,
    String type,
    String id,
    Map<String, Object?> row,
    String now,
  ) => _insert('sync_outbox', {
    'id': _uuid.v4(),
    'shop_id': d.shopId,
    'operation_type': type,
    'entity_id': id,
    'payload': jsonEncode(row),
    'created_at': now,
  });

  Future<void> _insert(
    String table,
    Map<String, Object?> row,
  ) => _db.customStatement(
    'INSERT INTO $table (${row.keys.join(',')}) VALUES (${List.filled(row.length, '?').join(',')})',
    row.values.toList(),
  );
}
