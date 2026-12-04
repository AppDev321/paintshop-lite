import 'package:drift/drift.dart';
import '../../../core/database/app_database.dart' show AppDatabase;
import '../../activation/data/shop_setup_service.dart';
import '../../billing/models/lite_payment.dart';
import '../models/lite_report.dart';

class LiteReportsRepository {
  LiteReportsRepository(this._db, this._setup);

  final AppDatabase _db;
  final ShopSetupService _setup;

  void _validateDates(String start, String end) {
    bool valid(String date) {
      final parsed = DateTime.tryParse(date);
      return date.length == 10 && parsed != null &&
          parsed.toIso8601String().substring(0,10) == date;
    }
    if (!valid(start) || !valid(end) || start.compareTo(end)>0) {
      throw const FormatException('Report ki tareekh check karein.');
    }
  }

  Future<LiteReport> summary(String start,String end) async {
    _validateDates(start,end);
    final d=await _setup.details();
    final row=await _db.customSelect(
      '''WITH period_bills AS (
           SELECT b.id,b.customer_id,b.total,
             max(0,b.total-coalesce((SELECT sum(p.amount) FROM bill_payments p
               WHERE p.shop_id=b.shop_id AND p.bill_id=b.id AND p.status='confirmed'
                 AND p.business_date<=?3),0)+coalesce((SELECT sum(f.amount) FROM refunds f
               WHERE f.shop_id=b.shop_id AND f.bill_id=b.id AND f.return_id IS NULL AND f.status='confirmed'
                 AND f.business_date<=?3),0)-coalesce((SELECT sum(r.credit_offset) FROM returns r
               WHERE r.shop_id=b.shop_id AND r.bill_id=b.id AND r.status='confirmed'
                 AND r.business_date<=?3),0)) AS remaining_credit
           FROM bills b WHERE b.shop_id=?1 AND b.status='confirmed'
             AND b.business_date BETWEEN ?2 AND ?3
         ), sales AS (
           SELECT count(*) AS bill_count,coalesce(sum(total),0) AS sales FROM period_bills
         ), new_credit AS (
           SELECT customer_id,sum(remaining_credit) AS amount FROM period_bills
           WHERE customer_id IS NOT NULL AND remaining_credit>0 GROUP BY customer_id
         ), new_due AS (
           SELECT coalesce(sum(min(n.amount,max(0,
             coalesce((SELECT sum(b.total-coalesce((SELECT sum(p.amount) FROM bill_payments p
               WHERE p.shop_id=b.shop_id AND p.bill_id=b.id AND p.status='confirmed'
                 AND p.business_date<=?3),0)+coalesce((SELECT sum(f.amount) FROM refunds f
               WHERE f.shop_id=b.shop_id AND f.bill_id=b.id AND f.return_id IS NULL AND f.status='confirmed'
                 AND f.business_date<=?3),0)) FROM bills b
               WHERE b.shop_id=?1 AND b.customer_id=n.customer_id AND b.status='confirmed'
                 AND b.business_date<=?3),0)
             +coalesce((SELECT sum(p.amount) FROM customer_previous_dues p
               WHERE p.shop_id=?1 AND p.customer_id=n.customer_id AND p.status='confirmed'
                 AND p.business_date<=?3),0)
             -coalesce((SELECT sum(p.amount) FROM customer_payments p
               WHERE p.shop_id=?1 AND p.customer_id=n.customer_id AND p.status='confirmed'
                 AND p.business_date<=?3),0)
             -coalesce((SELECT sum(r.credit_offset) FROM returns r JOIN bills b
               ON b.shop_id=r.shop_id AND b.id=r.bill_id
               WHERE b.shop_id=?1 AND b.customer_id=n.customer_id AND b.status='confirmed'
                 AND r.status='confirmed' AND r.business_date<=?3),0)
           ))),0) AS new_due FROM new_credit n
         ), movements AS (
           SELECT 'billPayment' AS kind,amount,payment_method AS method FROM bill_payments
             WHERE shop_id=?1 AND status='confirmed' AND business_date BETWEEN ?2 AND ?3
           UNION ALL SELECT 'recovery',amount,payment_method FROM customer_payments
             WHERE shop_id=?1 AND status='confirmed' AND business_date BETWEEN ?2 AND ?3
           UNION ALL SELECT 'expense',amount,payment_method FROM expenses
             WHERE shop_id=?1 AND status='confirmed' AND business_date BETWEEN ?2 AND ?3
           UNION ALL SELECT 'painterPayment',amount,payment_method FROM painter_payments
             WHERE shop_id=?1 AND status='confirmed' AND business_date BETWEEN ?2 AND ?3
           UNION ALL SELECT 'refund',amount,payment_method FROM refunds
             WHERE shop_id=?1 AND status='confirmed' AND business_date BETWEEN ?2 AND ?3
         ), money AS (
           SELECT
             coalesce(sum(CASE WHEN kind='billPayment' THEN amount ELSE 0 END),0) AS bill_received,
             coalesce(sum(CASE WHEN kind='recovery' THEN amount ELSE 0 END),0) AS recovery,
             coalesce(sum(CASE WHEN kind='expense' THEN amount ELSE 0 END),0) AS expenses,
             coalesce(sum(CASE WHEN kind='painterPayment' THEN amount ELSE 0 END),0) AS commission_paid,
             coalesce(sum(CASE WHEN kind='refund' THEN amount ELSE 0 END),0) AS refunds,
             coalesce(sum(CASE WHEN kind IN ('billPayment','recovery') AND method='cash' THEN amount ELSE 0 END),0) AS cash_received,
             coalesce(sum(CASE WHEN kind IN ('billPayment','recovery') AND method='online' THEN amount ELSE 0 END),0) AS online_received,
             coalesce(sum(CASE WHEN kind IN ('expense','painterPayment','refund') AND method='cash' THEN amount ELSE 0 END),0) AS cash_paid,
             coalesce(sum(CASE WHEN kind IN ('expense','painterPayment','refund') AND method='online' THEN amount ELSE 0 END),0) AS online_paid
           FROM movements
         ), returned AS (
           SELECT coalesce(sum(total),0) AS returns_total,
             coalesce(sum(credit_offset),0) AS return_credit,
             coalesce(sum(total-credit_offset-coalesce((SELECT sum(f.amount) FROM refunds f
               WHERE f.shop_id=r.shop_id AND f.return_id=r.id AND f.status='confirmed'),0)),0) AS return_deduction
           FROM returns r WHERE r.shop_id=?1 AND r.status='confirmed' AND r.business_date BETWEEN ?2 AND ?3
         )
         SELECT sales.*,new_due.*,money.*,returned.*,
           coalesce((SELECT sum(amount) FROM customer_previous_dues
             WHERE shop_id=?1 AND status='confirmed' AND business_date BETWEEN ?2 AND ?3),0) AS previous_due,
           coalesce((SELECT sum(c.amount) FROM painter_commissions c
             JOIN bills b ON b.shop_id=c.shop_id AND b.id=c.bill_id
             WHERE c.shop_id=?1 AND c.status='confirmed' AND b.status='confirmed'
               AND c.business_date BETWEEN ?2 AND ?3),0) AS commission_earned
         FROM sales CROSS JOIN new_due CROSS JOIN money CROSS JOIN returned''',
      variables:[Variable(d.shopId),Variable(start),Variable(end)],
    ).getSingle();
    return LiteReport(
      sales:row.read<int>('sales'),billCount:row.read<int>('bill_count'),
      billReceived:row.read<int>('bill_received'),recovery:row.read<int>('recovery'),
      newDue:row.read<int>('new_due'),previousDueAdded:row.read<int>('previous_due'),
      returns:row.read<int>('returns_total'),returnCredit:row.read<int>('return_credit'),
      returnDeduction:row.read<int>('return_deduction'),
      refunds:row.read<int>('refunds'),expenses:row.read<int>('expenses'),
      commissionEarned:row.read<int>('commission_earned'),commissionPaid:row.read<int>('commission_paid'),
      cashReceived:row.read<int>('cash_received'),onlineReceived:row.read<int>('online_received'),
      cashPaid:row.read<int>('cash_paid'),onlinePaid:row.read<int>('online_paid'),
    );
  }

  Future<List<LiteTransaction>> history(String start,String end,{
    LiteTransactionType? type, PaymentMethod? method,int offset=0,
  }) async {
    _validateDates(start,end);
    final d=await _setup.details();
    final rows=await _db.customSelect(
      '''SELECT * FROM (
           SELECT b.id,'sale' AS kind,'Bill '||b.bill_number AS description,
             b.business_date,b.created_at,b.total AS amount,NULL AS method,b.id AS bill_id
           FROM bills b WHERE b.shop_id=?1 AND b.status='confirmed' AND b.business_date BETWEEN ?2 AND ?3
           UNION ALL
           SELECT p.id,'billPayment','Bill payment - '||b.bill_number,p.business_date,p.created_at,p.amount,p.payment_method,b.id
           FROM bill_payments p JOIN bills b ON b.shop_id=p.shop_id AND b.id=p.bill_id
           WHERE p.shop_id=?1 AND p.status='confirmed' AND p.business_date BETWEEN ?2 AND ?3
           UNION ALL
           SELECT p.id,'recovery','Wasooli - '||c.name,p.business_date,p.created_at,p.amount,p.payment_method,p.source_bill_id
           FROM customer_payments p JOIN customers c ON c.shop_id=p.shop_id AND c.id=p.customer_id
           WHERE p.shop_id=?1 AND p.status='confirmed' AND p.business_date BETWEEN ?2 AND ?3
           UNION ALL
           SELECT p.id,'previousDue','Purana udhar - '||c.name,p.business_date,p.created_at,p.amount,NULL,NULL
           FROM customer_previous_dues p JOIN customers c ON c.shop_id=p.shop_id AND c.id=p.customer_id
           WHERE p.shop_id=?1 AND p.status='confirmed' AND p.business_date BETWEEN ?2 AND ?3
           UNION ALL
           SELECT c.id,'commission','Commission - '||p.name,c.business_date,c.created_at,c.amount,NULL,c.bill_id
           FROM painter_commissions c JOIN painters p ON p.shop_id=c.shop_id AND p.id=c.painter_id
           JOIN bills b ON b.shop_id=c.shop_id AND b.id=c.bill_id
           WHERE c.shop_id=?1 AND c.status='confirmed' AND b.status='confirmed' AND c.business_date BETWEEN ?2 AND ?3
           UNION ALL
           SELECT p.id,'painterPayment','Painter payment - '||n.name,p.business_date,p.created_at,p.amount,p.payment_method,NULL
           FROM painter_payments p JOIN painters n ON n.shop_id=p.shop_id AND n.id=p.painter_id
           WHERE p.shop_id=?1 AND p.status='confirmed' AND p.business_date BETWEEN ?2 AND ?3
           UNION ALL
           SELECT id,'expense',description,business_date,created_at,amount,payment_method,NULL
           FROM expenses WHERE shop_id=?1 AND status='confirmed' AND business_date BETWEEN ?2 AND ?3
           UNION ALL
           SELECT r.id,'returned','Return - '||b.bill_number,r.business_date,r.created_at,r.total,NULL,r.bill_id
           FROM returns r JOIN bills b ON b.shop_id=r.shop_id AND b.id=r.bill_id
           WHERE r.shop_id=?1 AND r.status='confirmed' AND r.business_date BETWEEN ?2 AND ?3
           UNION ALL
           SELECT f.id,'refund','Refund - '||b.bill_number,f.business_date,f.created_at,f.amount,f.payment_method,f.bill_id
           FROM refunds f JOIN bills b ON b.shop_id=f.shop_id AND b.id=f.bill_id
           WHERE f.shop_id=?1 AND f.status='confirmed' AND f.business_date BETWEEN ?2 AND ?3
         ) WHERE (?4='' OR kind=?4) AND (?5='' OR method=?5)
         ORDER BY business_date DESC,created_at DESC,kind,id DESC LIMIT 50 OFFSET ?6''',
      variables:[Variable(d.shopId),Variable(start),Variable(end),Variable(type?.name??''),
        Variable(method?.name??''),Variable(offset<0?0:offset)],
    ).get();
    return rows.map((r){
      final payment=r.readNullable<String>('method');
      return LiteTransaction(
        id:r.read<String>('id'),type:LiteTransactionType.values.byName(r.read<String>('kind')),
        description:r.read<String>('description'),date:r.read<String>('business_date'),
        createdAt:r.read<String>('created_at'),amount:r.read<int>('amount'),
        method:payment==null?null:PaymentMethod.values.byName(payment),
        billId:r.readNullable<String>('bill_id'),
      );
    }).toList();
  }
}
