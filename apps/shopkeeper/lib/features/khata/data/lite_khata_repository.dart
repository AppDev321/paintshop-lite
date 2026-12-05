import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/widgets/history_day_summary.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../billing/models/lite_payment.dart';
import '../../subscription/data/license_write_guard.dart';
import '../models/khata.dart';
import 'customer_due_query.dart';

class LiteKhataRepository {
  LiteKhataRepository(this._db, this._setup, this._guard);

  final AppDatabase _db;
  final ShopSetupService _setup;
  final LicenseWriteGuard _guard;
  static const _uuid = Uuid();
  static const _painterTotals = '''coalesce((SELECT sum(c.amount) FROM painter_commissions c
             JOIN bills b ON b.shop_id=c.shop_id AND b.id=c.bill_id
             WHERE c.shop_id=p.shop_id AND c.painter_id=p.id
               AND c.status='confirmed' AND b.status='confirmed'),0) AS earned,
           coalesce((SELECT sum(x.amount) FROM painter_payments x
             WHERE x.shop_id=p.shop_id AND x.painter_id=p.id
               AND x.status='confirmed'),0) AS paid''';

  Future<List<KhataPerson>> customers(String search, {int offset = 0}) async {
    final d = await _setup.details();
    final term = search.trim().toLowerCase();
    final rows = await _db.customSelect(
      '''WITH page AS (
           SELECT c.id,c.name,c.phone,c.shop_id
           FROM customers c WHERE c.shop_id=? AND c.is_active=1
             AND (instr(lower(c.name),?)>0 OR instr(c.phone,?)>0)
           ORDER BY c.name COLLATE NOCASE,c.id LIMIT 40 OFFSET ?
         )
         SELECT c.id,c.name,c.phone,${customerDueSql('c.shop_id','c.id')} AS due
         FROM page c ORDER BY c.name COLLATE NOCASE,c.id''',
      variables:[Variable(d.shopId),Variable(term),Variable(term),Variable(offset<0?0:offset)],
    ).get();
    return rows.map((r)=>KhataPerson(r.read<String>('id'),r.read<String>('name'),
      r.read<String>('phone'),r.read<int>('due'),0)).toList();
  }

  Future<KhataPerson> customer(String id) async {
    final d = await _setup.details();
    final row = await _db.customSelect(
      "SELECT c.id,c.name,c.phone,${customerDueSql('c.shop_id','c.id')} AS due FROM customers c WHERE c.shop_id=? AND c.id=?",
      variables: [Variable(d.shopId), Variable(id)],
    ).getSingleOrNull();
    if (row == null) throw StateError('Customer nahi mila.');
    return KhataPerson(row.read<String>('id'),row.read<String>('name'),
      row.read<String>('phone'),row.read<int>('due'),0);
  }

  Future<int> balance(String id) async {
    final d = await _setup.details();
    return _balance(d.shopId,id);
  }

  Future<int> _balance(String shop,String id) async {
    final row = await _db.customSelect(
      "SELECT ${customerDueSql('?1','?2')} AS due FROM customers WHERE shop_id=?1 AND id=?2",
      variables:[Variable(shop),Variable(id)],
    ).getSingleOrNull();
    if (row == null) throw StateError('Customer nahi mila.');
    return row.read<int>('due');
  }

  Future<String> saveCustomer(String name,String phone,{String? id}) async {
    name=name.trim();
    phone=phone.trim().replaceAll(RegExp(r'[\s-]'),'');
    if(phone.startsWith('+92')) phone='0${phone.substring(3)}';
    if(name.isEmpty || name.length>120 || !RegExp(r'^03\d{9}$').hasMatch(phone)) {
      throw const FormatException('Naam aur mobile check karein.');
    }
    final d=await _setup.details();
    await _guard.requireWrite(shopId:d.shopId);
    final now=DateTime.now().toUtc().toIso8601String();
    return _db.transaction(() async {
      final online=await _online(d);
      final key=id??_uuid.v4();
      final duplicate=await _db.customSelect(
        'SELECT id FROM customers WHERE shop_id=? AND id<>? AND phone IN (?,?) LIMIT 1',
        variables:[Variable(d.shopId),Variable(key),Variable(phone),Variable('+92${phone.substring(1)}')],
      ).getSingleOrNull();
      if(duplicate!=null) throw StateError('Yeh mobile number pehle se mojood hai.');
      var version=1;
      final row=<String,Object?>{'id':key,'shop_id':d.shopId,'name':name,'phone':phone,
        'updated_at':now};
      if(id==null){
        row['created_at']=now;
        await _insert('customers',row);
      }else{
        final current=await _db.customSelect(
          'SELECT version FROM customers WHERE shop_id=? AND id=? AND is_active=1',
          variables:[Variable(d.shopId),Variable(id)],
        ).getSingleOrNull();
        if(current==null) throw StateError('Customer nahi mila.');
        version=current.read<int>('version')+1;
        await _db.customStatement(
          'UPDATE customers SET name=?,phone=?,updated_at=?,version=? WHERE shop_id=? AND id=?',
          [name,phone,now,version,d.shopId,id]);
      }
      row['version']=version;
      if(online) await _enqueue(d,id==null?'create_customer':'edit_customer',key,row,now);
      return key;
    });
  }

  Future<void> addPreviousDue(String customerId,int amount,{String notes=''}) =>
      _record(customerId,amount,notes:notes);

  Future<void> recover(String customerId,LitePayment payment,{String notes=''}) =>
      _record(customerId,payment.amount,method:payment.method,notes:notes);

  Future<void> _record(String customerId,int amount,{PaymentMethod? method,required String notes}) async {
    if(amount<=0 || amount>99999999999) throw const FormatException('Sahi raqam likhein.');
    final d=await _setup.details();
    await _guard.requireWrite(shopId:d.shopId);
    final time=DateTime.now().toUtc();
    final now=time.toIso8601String();
    final date=time.add(const Duration(hours:5)).toIso8601String().substring(0,10);
    await _db.transaction(() async {
      final online=await _online(d);
      final customer=await _db.customSelect(
        'SELECT id FROM customers WHERE shop_id=? AND id=? AND is_active=1',
        variables:[Variable(d.shopId),Variable(customerId)],
      ).getSingleOrNull();
      if(customer==null) throw StateError('Customer nahi mila.');
      if(method!=null && amount>await _balance(d.shopId,customerId)){
        throw StateError('Wasooli baqaya se zyada nahi ho sakti.');
      }
      final id=_uuid.v4();
      final row=<String,Object?>{
        'id':id,'shop_id':d.shopId,'device_id':d.deviceId,'customer_id':customerId,
        'business_date':date,'amount':amount,'notes':notes.trim().isEmpty?null:notes.trim(),
        if(method!=null)'payment_method':method.name,
        'created_at':now,'updated_at':now,
      };
      final table=method==null?'customer_previous_dues':'customer_payments';
      await _insert(table,row);
      if(online) await _enqueue(d,method==null?'add_previous_due':'recover_customer',id,row,now);
    });
  }

  static const _customerHistoryRows = '''SELECT * FROM (
        SELECT 'Bill '||b.bill_number AS label,b.created_at,b.business_date,b.id AS bill_id,
          b.total AS amount,coalesce((SELECT sum(p.amount) FROM bill_payments p
            WHERE p.shop_id=b.shop_id AND p.bill_id=b.id AND p.status='confirmed'),0)
          -coalesce((SELECT sum(f.amount) FROM refunds f WHERE f.shop_id=b.shop_id AND f.bill_id=b.id AND f.return_id IS NULL AND f.status='confirmed'),0) AS paid,
          b.id AS entry_id
        FROM bills b WHERE b.shop_id=?1 AND b.customer_id=?2 AND b.status='confirmed'
        UNION ALL
        SELECT 'Purana udhar',created_at,business_date,NULL,amount,NULL,id
        FROM customer_previous_dues WHERE shop_id=?1 AND customer_id=?2 AND status='confirmed'
        UNION ALL
        SELECT 'Wasooli - '||CASE payment_method WHEN 'cash' THEN 'Cash' ELSE 'Online' END,
          created_at,business_date,source_bill_id,-amount,NULL,id
        FROM customer_payments WHERE shop_id=?1 AND customer_id=?2 AND status='confirmed'
        UNION ALL
        SELECT 'Return - udhar adjustment',r.created_at,r.business_date,r.bill_id,-r.credit_offset,NULL,r.id
        FROM returns r JOIN bills b ON b.shop_id=r.shop_id AND b.id=r.bill_id
        WHERE b.shop_id=?1 AND b.customer_id=?2 AND b.status='confirmed'
          AND r.status='confirmed' AND r.credit_offset>0
      ) WHERE business_date>=coalesce(nullif(?3,''),'0000-01-01') AND business_date<=coalesce(nullif(?4,''),'9999-12-31')''';

  Future<List<KhataEntry>> history(String id,{int offset = 0, int limit = 50,String startDate='',String endDate=''}) async {
    final d=await _setup.details();
    final rows=await _db.customSelect(
      '''$_customerHistoryRows
         ORDER BY business_date DESC,created_at DESC,entry_id DESC LIMIT ?6 OFFSET ?5''',
      variables:[Variable(d.shopId),Variable(id),Variable(startDate),Variable(endDate),Variable(offset<0?0:offset),Variable(limit.clamp(1,51).toInt())],
    ).get();
    return rows.map((r)=>KhataEntry(r.read<String>('label'),r.read<String>('created_at'),
      r.read<int>('amount'),r.readNullable<String>('bill_id'),billPaid:r.readNullable<int>('paid'),businessDate:r.read<String>('business_date'))).toList();
  }

  Future<List<PainterBalance>> painters(String search, {int offset = 0}) async {
    final d = await _setup.details();
    final term = search.trim().toLowerCase();
    final rows = await _db.customSelect(
      '''WITH page AS (
           SELECT p.id,p.name,p.phone,p.shop_id
           FROM painters p WHERE p.shop_id=? AND p.is_active=1
             AND (instr(lower(p.name),?)>0 OR instr(coalesce(p.phone,''),?)>0)
           ORDER BY p.name COLLATE NOCASE,p.id LIMIT 40 OFFSET ?
         )
         SELECT p.id,p.name,p.phone,$_painterTotals
         FROM page p ORDER BY p.name COLLATE NOCASE,p.id''',
      variables: [Variable(d.shopId), Variable(term), Variable(term),
        Variable(offset < 0 ? 0 : offset)],
    ).get();
    return rows.map(_painterBalance).toList();
  }

  Future<PainterBalance> painterBalance(String id) async {
    final d = await _setup.details();
    return _loadPainter(d.shopId, id);
  }

  PainterBalance _painterBalance(QueryRow row) => PainterBalance(
    id: row.read<String>('id'), name: row.read<String>('name'),
    phone: row.readNullable<String>('phone') ?? '',
    earned: row.read<int>('earned'), paid: row.read<int>('paid'),
  );

  Future<PainterBalance> _loadPainter(String shop, String id) async {
    final row = await _db.customSelect(
      '''SELECT p.id,p.name,p.phone,
           $_painterTotals
         FROM painters p WHERE p.shop_id=? AND p.id=?''',
      variables: [Variable(shop),Variable(id)],
    ).getSingleOrNull();
    if (row == null) throw StateError('Painter nahi mila.');
    return _painterBalance(row);
  }

  Future<String> savePainter(String name, String phone, {String? id}) async {
    name = name.trim();
    phone = phone.trim().replaceAll(RegExp(r'[\s-]'), '');
    if (phone.startsWith('+92')) phone = '0${phone.substring(3)}';
    if (name.isEmpty || name.length > 120 ||
        (phone.isNotEmpty && !RegExp(r'^03\d{9}$').hasMatch(phone))) {
      throw const FormatException('Naam aur mobile check karein.');
    }
    final d = await _setup.details();
    await _guard.requireWrite(shopId: d.shopId);
    final now = DateTime.now().toUtc().toIso8601String();
    return _db.transaction(() async {
      final online = await _online(d);
      final key = id ?? _uuid.v4();
      final duplicate = await _db.customSelect(
        '''SELECT id FROM painters WHERE shop_id=? AND id<>?
           AND ((?<>'' AND phone IN (?,?)) OR
             (?='' AND lower(trim(name))=lower(?) AND coalesce(phone,'')=''))
           LIMIT 1''',
        variables: [Variable(d.shopId),Variable(key),Variable(phone),Variable(phone),
          Variable(phone.isEmpty?'':'+92${phone.substring(1)}'),Variable(phone),Variable(name)],
      ).getSingleOrNull();
      if (duplicate != null) throw StateError('Yeh painter pehle se mojood hai.');
      final row = <String,Object?>{
        'id':key,'shop_id':d.shopId,'name':name,
        'phone':phone.isEmpty?null:phone,'updated_at':now,
      };
      if (id == null) {
        row['created_at'] = now;
        await _insert('painters',row);
        row['version'] = 1;
      } else {
        final existing = await _db.customSelect(
          'SELECT version FROM painters WHERE shop_id=? AND id=? AND is_active=1',
          variables:[Variable(d.shopId),Variable(id)],
        ).getSingleOrNull();
        if (existing == null) throw StateError('Painter nahi mila.');
        final version = existing.read<int>('version')+1;
        await _db.customStatement(
          'UPDATE painters SET name=?,phone=?,updated_at=?,version=? WHERE shop_id=? AND id=?',
          [name,phone.isEmpty?null:phone,now,version,d.shopId,id],
        );
        row['version'] = version;
      }
      if (online) await _enqueue(d,id==null?'create_painter':'edit_painter',key,row,now);
      return key;
    });
  }

  Future<void> payPainter(String id, LitePayment payment, {String notes = ''}) async {
    if (payment.amount <= 0 || payment.amount > 99999999999) {
      throw const FormatException('Sahi raqam likhein.');
    }
    final d = await _setup.details();
    await _guard.requireWrite(shopId:d.shopId);
    final time = DateTime.now().toUtc();
    final now = time.toIso8601String();
    final date = time.add(const Duration(hours:5)).toIso8601String().substring(0,10);
    await _db.transaction(() async {
      final online = await _online(d);
      final painter = await _loadPainter(d.shopId,id);
      if (payment.amount > painter.remaining) {
        throw StateError('Payment baqi commission se zyada nahi ho sakti.');
      }
      final paymentId = _uuid.v4();
      final row = <String,Object?>{
        'id':paymentId,'shop_id':d.shopId,'device_id':d.deviceId,
        'painter_id':id,'business_date':date,'amount':payment.amount,
        'payment_method':payment.method.name,'notes':notes.trim().isEmpty?null:notes.trim(),
        'created_at':now,'updated_at':now,
      };
      await _insert('painter_payments',row);
      if (online) await _enqueue(d,'pay_painter',paymentId,row,now);
    });
  }

  static const _painterHistoryRows = '''SELECT * FROM (
           SELECT 'Commission - '||b.bill_number AS label,c.created_at,c.business_date,
             c.bill_id,c.amount,c.id AS entry_id
           FROM painter_commissions c JOIN bills b ON b.shop_id=c.shop_id AND b.id=c.bill_id
           WHERE c.shop_id=?1 AND c.painter_id=?2 AND c.status='confirmed' AND b.status='confirmed'
           UNION ALL
           SELECT 'Payment - '||CASE payment_method WHEN 'cash' THEN 'Cash' ELSE 'Online' END,
             created_at,business_date,NULL,-amount,id
           FROM painter_payments WHERE shop_id=?1 AND painter_id=?2 AND status='confirmed'
         ) WHERE business_date>=coalesce(nullif(?3,''),'0000-01-01') AND business_date<=coalesce(nullif(?4,''),'9999-12-31')''';

  Future<List<KhataEntry>> painterHistory(String id,{
    int offset = 0, int limit = 50,String startDate = '',String endDate = '',
  }) async {
    final d = await _setup.details();
    final rows = await _db.customSelect(
      '''$_painterHistoryRows
         ORDER BY business_date DESC,created_at DESC,entry_id DESC LIMIT ?6 OFFSET ?5''',
      variables:[Variable(d.shopId),Variable(id),Variable(startDate),Variable(endDate),
        Variable(offset<0?0:offset),Variable(limit.clamp(1,51).toInt())],
    ).get();
    return rows.map((r)=>KhataEntry(r.read<String>('label'),r.read<String>('created_at'),
      r.read<int>('amount'),r.readNullable<String>('bill_id'),businessDate:r.read<String>('business_date'))).toList();
  }

  Future<List<HistoryDaySummary>> historyDays(
    bool painter, String id, {
    String startDate = '', String endDate = '', String? before,
  }) => _historySummaries(painter, id, startDate, endDate, before: before);

  Future<HistoryDaySummary> historyPeriod(
    bool painter, String id, {
    String startDate = '', String endDate = '',
  }) async => (await _historySummaries(
    painter, id, startDate, endDate, period: true,
  )).single;

  Future<List<HistoryDaySummary>> _historySummaries(
    bool painter, String id, String start, String end, {
    String? before, bool period = false,
  }) async {
    final d = await _setup.details();
    final source = painter ? _painterHistoryRows : _customerHistoryRows;
    final total = painter
        ? "sum(CASE WHEN amount>0 THEN amount ELSE 0 END)"
        : "sum(CASE WHEN paid IS NOT NULL THEN amount-paid ELSE 0 END)";
    final secondary = painter
        ? "sum(CASE WHEN amount<0 THEN -amount ELSE 0 END)"
        : "sum(CASE WHEN label LIKE 'Wasooli - %' THEN -amount ELSE 0 END)";
    final saleColumns = painter ? '' :
        ",coalesce(sum(CASE WHEN paid IS NOT NULL THEN amount ELSE 0 END),0) AS sales,"
        "count(CASE WHEN paid IS NOT NULL THEN 1 END) AS bill_count";
    final rows = await _db.customSelect(
      '''SELECT ${period ? "''" : "business_date"} AS day,
        count(*) AS entry_count, coalesce($total,0) AS total,
        coalesce($secondary,0) AS secondary $saleColumns
        FROM ($source)
        ${period ? '' : "WHERE business_date<coalesce(nullif(?5,''),'9999-12-31') GROUP BY business_date ORDER BY business_date DESC LIMIT 31"}''',
      variables: [
        Variable(d.shopId), Variable(id), Variable(start), Variable(end),
        if (!period) Variable(before ?? ''),
      ],
    ).get();
    return rows.map((row) => HistoryDaySummary(
      date: row.read<String>('day'),
      count: row.read<int>('entry_count'),
      total: row.read<int>('total'),
      secondary: row.read<int>('secondary'),
      sales: painter ? null : row.read<int>('sales'),
      billCount: painter ? null : row.read<int>('bill_count'),
    )).toList(growable: false);
  }

  Future<bool> _online(ActivationDetails d) async {
    final row=await _db.customSelect(
      '''SELECT s.connectivity_mode FROM shops s JOIN shop_devices d ON d.shop_id=s.id
         WHERE s.id=? AND d.id=? AND d.auth_user_id=? AND s.status='active' AND d.status='active' ''',
      variables:[Variable(d.shopId),Variable(d.deviceId),Variable(d.authUserId)],
    ).getSingleOrNull();
    if(row==null) throw StateError('Shop ya device verify nahi hui.');
    return row.read<String>('connectivity_mode')=='online_offline';
  }

  Future<void> _enqueue(ActivationDetails d,String type,String id,Map<String,Object?> row,String now) =>
      _insert('sync_outbox',{'id':_uuid.v4(),'shop_id':d.shopId,'operation_type':type,
        'entity_id':id,'payload':jsonEncode(row),'created_at':now});

  Future<void> _insert(String table,Map<String,Object?> row) =>
      _db.customStatement('INSERT INTO $table (${row.keys.join(',')}) VALUES (${List.filled(row.length,'?').join(',')})',row.values.toList());
}
