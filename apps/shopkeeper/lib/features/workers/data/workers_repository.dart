import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/database_provider.dart';
import '../../../core/database/operation_recorder.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../subscription/data/license_write_guard.dart';
import '../models/worker_summary.dart';

final workersRepositoryProvider = Provider<WorkersRepository>((ref) {
  return WorkersRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
    ref.watch(licenseWriteGuardProvider),
  );
});

class WorkersRepository {
  WorkersRepository(this._db, this._setup, this._guard)
    : _recorder = OperationRecorder(_db);

  final AppDatabase _db;
  final ShopSetupService _setup;
  final LicenseWriteGuard _guard;
  final OperationRecorder _recorder;
  static const _uuid = Uuid();

  Future<List<QueryRow>> _query(String sql, List<String> values) {
    return _db
        .customSelect(
          sql,
          variables: values.map((value) => Variable<String>(value)).toList(),
        )
        .get();
  }

  Future<QueryRow> _actor(ActivationDetails details) async {
    final rows = await _query(
      '''SELECT w.id, w.role FROM local_device_state s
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
    return rows.single;
  }

  Future<List<WorkerSummary>> list() async {
    final details = await _setup.details();
    final actor = await _actor(details);
    final rows = await _query(
      '''SELECT w.id, w.name, w.phone, w.role, w.status,
         COALESCE(SUM(l.debit_amount - l.credit_amount), 0) AS balance
         FROM workers w
         LEFT JOIN accounts a ON a.shop_id = w.shop_id
           AND a.worker_id = w.id AND a.account_category = 'cash'
         LEFT JOIN ledger_entries l ON l.shop_id = a.shop_id
           AND l.account_id = a.id
         WHERE w.shop_id = ? GROUP BY w.id
         ORDER BY w.role = 'owner' DESC, w.status = 'active' DESC,
           w.name COLLATE NOCASE''',
      [details.shopId],
    );
    final selected = actor.read<String>('id');
    return rows
        .map(
          (row) => WorkerSummary(
            id: row.read<String>('id'),
            name: row.read<String>('name'),
            phone: row.readNullable<String>('phone'),
            isOwner: row.read<String>('role') == 'owner',
            active: row.read<String>('status') == 'active',
            selected: row.read<String>('id') == selected,
            balance: row.read<int>('balance'),
          ),
        )
        .toList();
  }

  Future<void> select(String id) => _setup.selectWorker(id);

  Future<void> _mutate(
    Future<void> Function(ActivationDetails, String, String, String) action,
  ) async {
    final details = await _setup.details();
    await _guard.requireWrite(shopId: details.shopId);
    await _db.transaction(() async {
      final actor = await _actor(details);
      if (actor.read<String>('role') != 'owner') {
        throw StateError('Sirf malik worker manage kar sakta hai.');
      }
      await action(
        details,
        actor.read<String>('id'),
        DateTime.now().toUtc().toIso8601String(),
        _uuid.v4(),
      );
    });
  }

  WorkerDetails _validate(WorkerDetails input) {
    final error =
        WorkerDetails.validateName(input.name) ??
        WorkerDetails.validatePhone(input.phone);
    if (error != null) {
      throw FormatException(error);
    }
    return WorkerDetails(name: input.name.trim(), phone: input.phone.trim());
  }

  Future<QueryRow> _worker(ActivationDetails details, String id) async {
    final rows = await _query(
      'SELECT * FROM workers WHERE shop_id = ? AND id = ?',
      [details.shopId, id],
    );
    if (rows.length != 1 || rows.single.read<String>('role') == 'owner') {
      throw StateError('Is worker ko change nahi kar sakte.');
    }
    return rows.single;
  }

  Future<void> _uniqueName(
    ActivationDetails details,
    String name,
    String id,
  ) async {
    final rows = await _query(
      '''SELECT id FROM workers WHERE shop_id = ? AND id <> ?
         AND lower(trim(name)) = lower(?)''',
      [details.shopId, id, name],
    );
    if (rows.isNotEmpty) {
      throw StateError('Is naam ka worker pehle se mojood hai.');
    }
  }

  Future<void> add(WorkerDetails input) =>
      _mutate((details, actor, now, operation) async {
        final worker = _validate(input);
        final id = _uuid.v4();
        final accountId = _uuid.v4();
        await _uniqueName(details, worker.name, id);
        await _db.customStatement(
          '''INSERT INTO workers
             (id,shop_id,name,phone,role,created_at,updated_at)
             VALUES (?,?,?,?,'worker',?,?)''',
          [
            id,
            details.shopId,
            worker.name,
            worker.phone.isEmpty ? null : worker.phone,
            now,
            now,
          ],
        );
        await _db.customStatement(
          '''INSERT INTO accounts
             (id,shop_id,name,account_type,account_category,worker_id,
              created_at,updated_at)
             VALUES (?,?,?,'asset','cash',?,?,?)''',
          [accountId, details.shopId, '${worker.name} Cash', id, now, now],
        );
        await _recorder.record(
          details,
          actor,
          now,
          operation,
          'create_worker',
          id,
          {
            'id': id,
            'name': worker.name,
            'phone': worker.phone.isEmpty ? null : worker.phone,
            'role': 'worker',
            'status': 'active',
            'cash_account': {
              'id': accountId,
              'name': '${worker.name} Cash',
              'worker_id': id,
              'category': 'cash',
            },
          },
        );
      });

  Future<void> edit(String id, WorkerDetails input) => _mutate((
    details,
    actor,
    now,
    operation,
  ) async {
    final old = await _worker(details, id);
    final worker = _validate(input);
    await _uniqueName(details, worker.name, id);
    await _db.customStatement(
      '''UPDATE workers SET name = ?, phone = ?, updated_at = ?,
             version = version + 1 WHERE shop_id = ? AND id = ?''',
      [
        worker.name,
        worker.phone.isEmpty ? null : worker.phone,
        now,
        details.shopId,
        id,
      ],
    );
    await _db.customStatement(
      '''UPDATE accounts SET name = ?, updated_at = ?, version = version + 1
             WHERE shop_id = ? AND worker_id = ? AND account_category = 'cash'
               AND name <> ?''',
      ['${worker.name} Cash', now, details.shopId, id, '${worker.name} Cash'],
    );
    await _recorder.record(
      details,
      actor,
      now,
      operation,
      'edit_worker',
      id,
      {
        'name': worker.name,
        'phone': worker.phone.isEmpty ? null : worker.phone,
        'version': old.read<int>('version') + 1,
      },
      before: {
        'name': old.read<String>('name'),
        'phone': old.readNullable<String>('phone'),
        'version': old.read<int>('version'),
      },
    );
  });

  Future<void> setActive(String id, bool active) => _mutate((
    details,
    actor,
    now,
    operation,
  ) async {
    final old = await _worker(details, id);
    final status = active ? 'active' : 'inactive';
    if (old.read<String>('status') == status) {
      return;
    }
    final cash = await _query(
      '''SELECT a.id, COALESCE(SUM(l.debit_amount-l.credit_amount),0)
             AS balance FROM accounts a LEFT JOIN ledger_entries l
             ON l.shop_id = a.shop_id AND l.account_id = a.id
             WHERE a.shop_id = ? AND a.worker_id = ?
             AND a.account_category = 'cash' GROUP BY a.id''',
      [details.shopId, id],
    );
    if (!active && cash.any((row) => row.read<int>('balance') != 0)) {
      throw StateError('Pehle worker ke cash account ka balance zero karein.');
    }
    await _db.customStatement(
      '''UPDATE workers SET status = ?, deactivated_at = ?, updated_at = ?,
             version = version + 1 WHERE shop_id = ? AND id = ?''',
      [status, active ? null : now, now, details.shopId, id],
    );
    if (active && cash.isEmpty) {
      await _db.customStatement(
        '''INSERT INTO accounts
               (id,shop_id,name,account_type,account_category,worker_id,
                created_at,updated_at)
               VALUES (?,?,?,'asset','cash',?,?,?)''',
        [
          _uuid.v4(),
          details.shopId,
          '${old.read<String>('name')} Cash',
          id,
          now,
          now,
        ],
      );
    } else {
      await _db.customStatement(
        '''UPDATE accounts SET is_active = ?, updated_at = ?,
               version = version + 1 WHERE shop_id = ? AND worker_id = ?
               AND account_category = 'cash' ''',
        [active ? 1 : 0, now, details.shopId, id],
      );
    }
    if (!active) {
      await _db.customStatement(
        '''UPDATE local_device_state SET last_selected_worker_id = NULL
               WHERE last_selected_worker_id = ? AND device_id IN
               (SELECT id FROM shop_devices WHERE shop_id = ?)''',
        [id, details.shopId],
      );
    }
    await _recorder.record(
      details,
      actor,
      now,
      operation,
      'worker_status',
      id,
      {'status': status, 'version': old.read<int>('version') + 1},
      before: {'status': old.read<String>('status')},
    );
  });
}
