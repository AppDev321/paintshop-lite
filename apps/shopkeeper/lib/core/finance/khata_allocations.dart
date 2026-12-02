import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart' show AppDatabase;

class KhataAllocations {
  KhataAllocations(this.db);
  final AppDatabase db;
  static const _uuid = Uuid();

  // Allocate only to confirmed outstanding purchases, oldest first.
  // Any remainder settles non-bill debt, such as an opening balance.
  Future<List<Map<String, Object?>>> customer(
    String shop,
    String customer,
    String payment,
    int amount,
    String now,
  ) async {
    final rows = await db
        .customSelect(
          '''SELECT p.id,
         p.total_amount - coalesce((SELECT sum(bp.amount)
           FROM bill_payments bp WHERE bp.shop_id=b.shop_id AND bp.bill_id=b.id
             AND bp.status='confirmed'),0)
         - coalesce((SELECT sum(a.amount) FROM customer_payment_allocations a
           JOIN customer_payments cp ON cp.shop_id=a.shop_id AND cp.id=a.payment_id
           WHERE a.shop_id=p.shop_id AND a.purchase_id=p.id AND cp.status='confirmed'),0) AS due
         FROM bill_purchases p JOIN bills b ON b.shop_id=p.shop_id AND b.id=p.bill_id
         WHERE b.shop_id=? AND b.customer_id=? AND b.status='confirmed'
         AND (SELECT count(*) FROM bill_purchases x WHERE x.shop_id=b.shop_id AND x.bill_id=b.id)=1
         ORDER BY b.business_date,b.created_at,b.id''',
          variables: [Variable<String>(shop), Variable<String>(customer)],
        )
        .get();
    return _allocate(
      rows,
      shop,
      payment,
      amount,
      now,
      'customer_payment_allocations',
      'purchase_id',
    );
  }

  Future<List<Map<String, Object?>>> painter(
    String shop,
    String painter,
    String payment,
    int amount,
    String now,
  ) async {
    final rows = await db
        .customSelect(
          '''SELECT c.id,c.amount-coalesce((SELECT sum(a.amount)
         FROM painter_payment_allocations a JOIN painter_payments pp
           ON pp.shop_id=a.shop_id AND pp.id=a.payment_id
         WHERE a.shop_id=c.shop_id AND a.commission_id=c.id AND pp.status='confirmed'),0)
         -coalesce((SELECT sum(a.amount) FROM return_commission_adjustments a JOIN returns r ON r.shop_id=a.shop_id AND r.id=a.return_id WHERE a.shop_id=c.shop_id AND a.commission_id=c.id AND r.status='confirmed'),0) AS due
         FROM painter_commissions c JOIN bill_painters bp
           ON bp.shop_id=c.shop_id AND bp.id=c.bill_painter_id
         WHERE c.shop_id=? AND bp.painter_id=? AND c.status='confirmed'
         ORDER BY c.business_date,c.created_at,c.id''',
          variables: [Variable<String>(shop), Variable<String>(painter)],
        )
        .get();
    return _allocate(
      rows,
      shop,
      payment,
      amount,
      now,
      'painter_payment_allocations',
      'commission_id',
    );
  }

  Future<List<Map<String, Object?>>> _allocate(
    List<QueryRow> rows,
    String shop,
    String payment,
    int amount,
    String now,
    String table,
    String key,
  ) async {
    final allocations = <Map<String, Object?>>[];
    for (final row in rows) {
      if (amount <= 0) {
        break;
      }
      final due = row.read<int>('due');
      if (due <= 0) {
        continue;
      }
      final applied = amount < due ? amount : due;
      final id = _uuid.v4();
      final target = row.read<String>('id');
      await db.customStatement(
        'INSERT INTO $table (id,shop_id,payment_id,$key,amount,created_at,updated_at) VALUES (?,?,?,?,?,?,?)',
        [id, shop, payment, target, applied, now, now],
      );
      allocations.add({'id': id, key: target, 'amount': applied});
      amount -= applied;
    }
    return allocations;
  }
}
