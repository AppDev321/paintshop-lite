import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/database_provider.dart';
import '../../../core/database/operation_recorder.dart';
import '../../../core/finance/ledger_repository.dart';
import '../../../core/finance/khata_allocations.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../subscription/data/license_write_guard.dart';
import '../models/khata.dart';

final khataRepositoryProvider = Provider<KhataRepository>(
  (ref) => KhataRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
    ref.watch(licenseWriteGuardProvider),
  ),
);

class KhataRepository {
  KhataRepository(this.db, this.setup, this.guard);
  final AppDatabase db;
  final ShopSetupService setup;
  final LicenseWriteGuard guard;
  static const _uuid = Uuid();

  Future<List<QueryRow>> _query(String sql, List<String> args) => db
      .customSelect(
        sql,
        variables: args.map((v) => Variable<String>(v)).toList(),
      )
      .get();

  Future<String> _actor(ActivationDetails d) async {
    final rows = await _query(
      '''SELECT w.id FROM local_device_state s
         JOIN shop_devices d ON d.id=s.device_id
         JOIN workers w ON w.shop_id=d.shop_id AND w.id=s.last_selected_worker_id
         WHERE d.shop_id=? AND d.id=? AND d.auth_user_id=?
           AND d.status='active' AND w.status='active' ''',
      [d.shopId, d.deviceId, d.authUserId],
    );
    if (rows.length != 1) {
      throw StateError('Worker dobara select karein.');
    }
    return rows.single.read<String>('id');
  }

  Future<List<KhataPerson>> people(
    bool painter,
    String search, {
    String? id,
    int offset = 0,
  }) async {
    final d = await setup.details();
    await _actor(d);
    return _people(d, painter, search, id: id, offset: offset);
  }

  Future<List<KhataPerson>> _people(
    ActivationDetails d,
    bool painter,
    String search, {
    String? id,
    int offset = 0,
  }) async {
    final table = painter ? 'painters' : 'customers';
    final key = painter ? 'painter_id' : 'customer_id';
    final due = painter ? 'painter_payable' : 'customer_receivable';
    final advance = painter ? 'painter_advance' : 'customer_advance';
    final sign = painter
        ? 'credit_amount-debit_amount'
        : 'debit_amount-credit_amount';
    final term = search.trim().toLowerCase();
    final pending = painter
        ? '0'
        : '''(SELECT count(*) FROM bills b
      WHERE b.shop_id=p.shop_id AND b.customer_id=p.id AND b.status='confirmed'
      AND coalesce((SELECT sum(x.total_amount) FROM bill_purchases x WHERE x.shop_id=b.shop_id AND x.bill_id=b.id),0)
      > coalesce((SELECT sum(x.amount) FROM bill_payments x WHERE x.shop_id=b.shop_id AND x.bill_id=b.id AND x.status='confirmed'),0)
      + coalesce((SELECT sum(x.amount) FROM customer_payment_allocations x
        JOIN bill_purchases bp ON bp.shop_id=x.shop_id AND bp.id=x.purchase_id
        JOIN customer_payments cp ON cp.shop_id=x.shop_id AND cp.id=x.payment_id
        WHERE bp.shop_id=b.shop_id AND bp.bill_id=b.id AND cp.status='confirmed'),0))''';
    final rows = await _query(
      '''SELECT p.id,p.name,p.phone,$pending AS pending_bills,
         coalesce(sum(CASE WHEN a.system_code='$due' THEN $sign ELSE 0 END),0) AS balance,
         coalesce(sum(CASE WHEN a.system_code='$advance' THEN -($sign) ELSE 0 END),0) AS advance
         FROM $table p LEFT JOIN ledger_entries e ON e.shop_id=p.shop_id AND e.$key=p.id
         LEFT JOIN accounts a ON a.shop_id=e.shop_id AND a.id=e.account_id
         WHERE p.shop_id=? AND p.is_active=1
           AND (?='' OR p.id=?) AND (instr(lower(p.name),?)>0 OR instr(coalesce(p.phone,''),?)>0)
         GROUP BY p.id,p.name,p.phone ORDER BY CASE WHEN balance>0 THEN 0 WHEN advance>0 THEN 1 ELSE 2 END,p.name COLLATE NOCASE,p.id
         LIMIT 40 OFFSET CAST(? AS INTEGER)''',
      [d.shopId, id ?? '', id ?? '', term, term, offset.toString()],
    );
    return rows
        .map(
          (r) => KhataPerson(
            r.read<String>('id'),
            r.read<String>('name'),
            r.readNullable<String>('phone') ?? '',
            r.read<int>('balance'),
            r.read<int>('advance'),
            pendingBills: r.read<int>('pending_bills'),
          ),
        )
        .toList();
  }

  Future<List<KhataEntry>> history(
    bool painter,
    String id, {
    int offset = 0,
    String startDate = '',
    String endDate = '',
  }) async {
    final d = await setup.details();
    await _actor(d);
    if (!painter) {
      final rows = await _query(
        '''SELECT 'Bill ' || b.bill_number AS description,b.created_at,b.id AS bill_id,
          coalesce((SELECT sum(p.total_amount) FROM bill_purchases p WHERE p.shop_id=b.shop_id AND p.bill_id=b.id),0) AS amount,
          coalesce((SELECT sum(p.amount) FROM bill_payments p WHERE p.shop_id=b.shop_id AND p.bill_id=b.id AND p.status='confirmed'),0)
          + coalesce((SELECT sum(a.amount) FROM customer_payment_allocations a JOIN bill_purchases p ON p.shop_id=a.shop_id AND p.id=a.purchase_id
            JOIN customer_payments cp ON cp.shop_id=a.shop_id AND cp.id=a.payment_id WHERE p.shop_id=b.shop_id AND p.bill_id=b.id AND cp.status='confirmed'),0) AS paid
          FROM bills b WHERE b.shop_id=? AND b.customer_id=? AND b.status='confirmed'
          AND (?='' OR b.business_date>=?) AND (?='' OR b.business_date<=?)
          UNION ALL
          SELECT t.description,t.created_at,NULL,sum(e.debit_amount-e.credit_amount),NULL
          FROM ledger_entries e JOIN financial_transactions t ON t.shop_id=e.shop_id AND t.id=e.transaction_id
          WHERE e.shop_id=? AND e.customer_id=? AND (?='' OR t.business_date>=?) AND (?='' OR t.business_date<=?) AND NOT EXISTS
            (SELECT 1 FROM bills b WHERE b.shop_id=t.shop_id AND b.id=t.source_id AND b.status='confirmed')
          GROUP BY t.id,t.description,t.created_at
          ORDER BY created_at DESC,bill_id DESC LIMIT 50 OFFSET CAST(? AS INTEGER)''',
        [
          d.shopId,
          id,
          startDate,
          startDate,
          endDate,
          endDate,
          d.shopId,
          id,
          startDate,
          startDate,
          endDate,
          endDate,
          offset.toString(),
        ],
      );
      return rows
          .map(
            (r) => KhataEntry(
              r.read<String>('description'),
              r.read<String>('created_at'),
              r.read<int>('amount'),
              r.readNullable<String>('bill_id'),
              billPaid: r.readNullable<int>('paid'),
            ),
          )
          .toList();
    }
    final key = painter ? 'painter_id' : 'customer_id';
    final rows = await _query(
      '''SELECT t.description,t.created_at,t.transaction_type,b.id AS bill_id,
         sum(e.debit_amount-e.credit_amount) AS amount
         FROM ledger_entries e JOIN financial_transactions t
           ON t.shop_id=e.shop_id AND t.id=e.transaction_id
         LEFT JOIN bills b ON b.shop_id=t.shop_id AND b.id=t.source_id AND b.status='confirmed'
         WHERE e.shop_id=? AND e.$key=? AND (?='' OR t.business_date>=?) AND (?='' OR t.business_date<=?)
         GROUP BY t.id,t.description,t.created_at,t.transaction_type,b.id
         ORDER BY t.created_at DESC,t.id DESC LIMIT 50 OFFSET CAST(? AS INTEGER)''',
      [d.shopId, id, startDate, startDate, endDate, endDate, offset.toString()],
    );
    return rows
        .map(
          (r) => KhataEntry(
            r.read<String>('description'),
            r.read<String>('created_at'),
            r.read<int>('amount') * (painter ? -1 : 1),
            r.readNullable<String>('bill_id'),
          ),
        )
        .toList();
  }

  Future<void> savePerson(
    bool painter,
    String name,
    String phone, {
    String? id,
  }) async {
    name = name.trim();
    phone = phone.trim().replaceAll(RegExp(r'[\s-]'), '');
    if (phone.startsWith('+92')) {
      phone = '0${phone.substring(3)}';
    }
    if (name.isEmpty ||
        (!painter || phone.isNotEmpty) &&
            !RegExp(r'^03\d{9}$').hasMatch(phone)) {
      throw const FormatException('Naam aur mobile check karein.');
    }
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    final table = painter ? 'painters' : 'customers';
    await db.transaction(() async {
      final actor = await _actor(d);
      final now = DateTime.now().toUtc().toIso8601String();
      final key = id ?? _uuid.v4();
      final duplicate = await _query(
        '''SELECT id FROM $table WHERE shop_id=? AND id<>? AND
           ((?<>'' AND phone IN (?,?)) OR (?='' AND lower(trim(name))=lower(?) AND coalesce(phone,'')=''))''',
        [
          d.shopId,
          key,
          phone,
          phone,
          phone.isEmpty ? '' : '+92${phone.substring(1)}',
          phone,
          name,
        ],
      );
      if (duplicate.isNotEmpty) {
        throw StateError('Yeh record pehle se hai.');
      }
      var version = 1;
      if (id == null) {
        await db.customStatement(
          'INSERT INTO $table (id,shop_id,name,phone,created_at,updated_at) VALUES (?,?,?,?,?,?)',
          [key, d.shopId, name, phone.isEmpty ? null : phone, now, now],
        );
      } else {
        final existing = await _query(
          'SELECT version FROM $table WHERE shop_id=? AND id=? AND is_active=1 AND merged_into_id IS NULL',
          [d.shopId, id],
        );
        if (existing.length != 1) {
          throw StateError('Record nahi mila.');
        }
        version = existing.single.read<int>('version') + 1;
        await db.customStatement(
          'UPDATE $table SET name=?,phone=?,updated_at=?,version=version+1 WHERE shop_id=? AND id=?',
          [name, phone.isEmpty ? null : phone, now, d.shopId, id],
        );
      }
      await OperationRecorder(db).record(
        d,
        actor,
        now,
        _uuid.v4(),
        id == null ? 'create_$table' : 'edit_$table',
        key,
        {'name': name, 'phone': phone, 'version': version},
      );
    });
  }

  Future<String> _system(
    ActivationDetails d,
    String code,
    String type,
    String now,
  ) async {
    final rows = await _query(
      'SELECT id FROM accounts WHERE shop_id=? AND system_code=?',
      [d.shopId, code],
    );
    if (rows.isNotEmpty) {
      return rows.single.read<String>('id');
    }
    final id = _uuid.v4();
    await db.customStatement(
      "INSERT INTO accounts (id,shop_id,name,account_type,account_category,system_code,created_at,updated_at) VALUES (?,?,?,?,'system',?,?,?)",
      [id, d.shopId, code, type, code, now, now],
    );
    return id;
  }

  Future<void> move(bool painter, String id, KhataMovement input) async {
    if (input.amount <= 0 || input.amount > 99999999999) {
      throw const FormatException('Sahi raqam likhein.');
    }
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    await db.transaction(() async {
      final actor = await _actor(d);
      final person = (await _people(d, painter, '', id: id)).single;
      if (!input.advance && input.amount > person.balance) {
        throw StateError('Raqam baqi hisaab se zyada hai.');
      }
      final accounts = await _query(
        '''SELECT a.id,coalesce(sum(e.debit_amount-e.credit_amount),0) AS balance
           FROM accounts a LEFT JOIN ledger_entries e ON e.shop_id=a.shop_id AND e.account_id=a.id
           WHERE a.shop_id=? AND a.id=? AND a.is_active=1 AND a.account_category IN ('cash','bank','wallet')
           GROUP BY a.id''',
        [d.shopId, input.account],
      );
      if (accounts.length != 1) {
        throw StateError('Payment account select karein.');
      }
      if (painter && accounts.single.read<int>('balance') < input.amount) {
        throw StateError('Account mein raqam kam hai.');
      }
      final now = DateTime.now().toUtc().toIso8601String();
      final date = businessDate(now);
      final table = painter ? 'painter_payments' : 'customer_payments';
      final key = painter ? 'painter_id' : 'customer_id';
      final type = input.advance
          ? 'advance'
          : painter
          ? 'payment'
          : 'recovery';
      final code = painter
          ? (input.advance ? 'painter_advance' : 'painter_payable')
          : (input.advance ? 'customer_advance' : 'customer_receivable');
      final system = await _system(
        d,
        code,
        painter
            ? (input.advance ? 'asset' : 'liability')
            : (input.advance ? 'liability' : 'asset'),
        now,
      );
      final payment = _uuid.v4();
      final op = _uuid.v4();
      await db.customStatement(
        '''INSERT INTO $table (id,shop_id,worker_id,device_id,business_date,$key,account_id,payment_type,
           amount,notes,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)''',
        [
          payment,
          d.shopId,
          actor,
          d.deviceId,
          date,
          id,
          input.account,
          type,
          input.amount,
          input.notes,
          now,
          now,
        ],
      );
      final ledger = await LedgerRepository(db).post(
        d,
        actor,
        now,
        op,
        payment,
        painter ? 'painter_$type' : 'customer_$type',
        input.advance
            ? 'Advance'
            : painter
            ? 'Painter payment'
            : 'Udhaar wasooli',
        painter ? system : input.account,
        painter ? input.account : system,
        input.amount,
        debitPainterId: painter ? id : null,
        creditCustomerId: painter ? null : id,
      );
      final allocations = input.advance
          ? <Map<String, Object?>>[]
          : painter
          ? await KhataAllocations(db)
                .painter(d.shopId, id, payment, input.amount, now)
          : await KhataAllocations(db)
                .customer(d.shopId, id, payment, input.amount, now);
      await OperationRecorder(db).record(d, actor, now, op, table, payment, {
        'allocations': allocations,
        key: id,
        'account_id': input.account,
        'payment_type': type,
        'amount': input.amount,
        'ledger': ledger,
      });
    });
  }

  Future<void> opening(
    bool painter,
    String id,
    int amount, {
    required bool advance,
  }) async {
    if (amount <= 0 || amount > 99999999999) {
      throw const FormatException('Sahi raqam likhein.');
    }
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    await db.transaction(() async {
      final actor = await _actor(d);
      await _people(d, painter, '', id: id).then((rows) => rows.single);
      final table = painter ? 'painter_payments' : 'customer_payments';
      final key = painter ? 'painter_id' : 'customer_id';
      final existing = await _query(
        "SELECT id FROM $table WHERE shop_id=? AND $key=? AND payment_type LIKE 'opening_%'",
        [d.shopId, id],
      );
      if (existing.isNotEmpty) {
        throw StateError('Opening pehle se darj hai.');
      }
      final now = DateTime.now().toUtc().toIso8601String();
      final payment = _uuid.v4();
      final op = _uuid.v4();
      final type = advance
          ? 'opening_advance'
          : painter
          ? 'opening_payable'
          : 'opening_due';
      final code = painter
          ? (advance ? 'painter_advance' : 'painter_payable')
          : (advance ? 'customer_advance' : 'customer_receivable');
      final debitPerson = painter ? advance : !advance;
      final system = await _system(
        d,
        code,
        debitPerson ? 'asset' : 'liability',
        now,
      );
      final equity = await _system(d, 'opening_equity', 'equity', now);
      await db.customStatement(
        'INSERT INTO $table (id,shop_id,worker_id,device_id,business_date,$key,payment_type,amount,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
        [
          payment,
          d.shopId,
          actor,
          d.deviceId,
          businessDate(now),
          id,
          type,
          amount,
          now,
          now,
        ],
      );
      final ledger = await LedgerRepository(db).post(
        d,
        actor,
        now,
        op,
        payment,
        type,
        'Purana hisaab',
        debitPerson ? system : equity,
        debitPerson ? equity : system,
        amount,
        debitCustomerId: !painter && debitPerson ? id : null,
        creditCustomerId: !painter && !debitPerson ? id : null,
        debitPainterId: painter && debitPerson ? id : null,
        creditPainterId: painter && !debitPerson ? id : null,
      );
      await OperationRecorder(db).record(d, actor, now, op, type, payment, {
        key: id,
        'amount': amount,
        'ledger': ledger,
      });
    });
  }

  Future<void> offset(bool painter, String id, int amount) async {
    if (amount <= 0) {
      throw const FormatException('Sahi raqam likhein.');
    }
    final d = await setup.details();
    await guard.requireWrite(shopId: d.shopId);
    await db.transaction(() async {
      final actor = await _actor(d);
      final person = (await _people(d, painter, '', id: id)).single;
      if (amount > person.balance || amount > person.advance) {
        throw StateError('Available advance ya baqi hisaab kam hai.');
      }
      final now = DateTime.now().toUtc().toIso8601String();
      final op = _uuid.v4();
      final payment = _uuid.v4();
      final table = painter ? 'painter_payments' : 'customer_payments';
      final key = painter ? 'painter_id' : 'customer_id';
      final type = painter ? 'offset' : 'advance_offset';
      final debit = await _system(
        d,
        painter ? 'painter_payable' : 'customer_advance',
        'liability',
        now,
      );
      final credit = await _system(
        d,
        painter ? 'painter_advance' : 'customer_receivable',
        'asset',
        now,
      );
      await db.customStatement(
        'INSERT INTO $table (id,shop_id,worker_id,device_id,business_date,$key,payment_type,amount,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
        [
          payment,
          d.shopId,
          actor,
          d.deviceId,
          businessDate(now),
          id,
          type,
          amount,
          now,
          now,
        ],
      );
      final ledger = await LedgerRepository(db).post(
        d,
        actor,
        now,
        op,
        payment,
        type,
        'Advance adjustment',
        debit,
        credit,
        amount,
        debitCustomerId: painter ? null : id,
        creditCustomerId: painter ? null : id,
        debitPainterId: painter ? id : null,
        creditPainterId: painter ? id : null,
      );
      final allocations = painter
          ? await KhataAllocations(db)
                .painter(d.shopId, id, payment, amount, now)
          : await KhataAllocations(db)
                .customer(d.shopId, id, payment, amount, now);
      await OperationRecorder(db).record(d, actor, now, op, type, payment, {
        key: id,
        'amount': amount,
        'allocations': allocations,
        'ledger': ledger,
      });
    });
  }
}
