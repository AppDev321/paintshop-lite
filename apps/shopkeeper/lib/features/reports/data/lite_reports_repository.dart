import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/widgets/history_day_summary.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../billing/models/lite_payment.dart';
import '../models/lite_report.dart';

class LiteReportsRepository {
  LiteReportsRepository(this._db, this._setup);

  final AppDatabase _db;
  final ShopSetupService _setup;

  static const _correctionEvents = r'''correction_audit AS (
           SELECT a.id,a.entity_id AS bill_id,a.created_at,
             CASE WHEN json_valid(a.before_data) THEN a.before_data ELSE '{}' END AS before_json,
             CASE WHEN json_valid(a.after_data) THEN a.after_data ELSE '{}' END AS after_json
           FROM bills b JOIN audit_history a
             ON a.shop_id=b.shop_id AND a.entity_type='bill' AND a.entity_id=b.id
           WHERE b.shop_id=?1 AND b.status='confirmed' AND b.business_date<=?3
             AND a.action='correct_bill'
             AND NOT EXISTS(SELECT 1 FROM sync_outbox o WHERE o.shop_id=a.shop_id AND o.entity_id=a.entity_id
               AND o.status='synced' AND o.last_error='RESOLVED_CLOUD'
               AND EXISTS(SELECT 1 FROM audit_history ar WHERE ar.shop_id=o.shop_id AND ar.id=o.id
                 AND ar.action='resolve_cloud_cash_correction')
               AND json_extract(CASE WHEN json_valid(o.payload) THEN o.payload ELSE '{}' END,'$.audit_id')=a.id)
         ), correction_events AS (
           SELECT id,bill_id,
             coalesce(date(json_extract(after_json,'$.updated_at'),'+5 hours'),
               date(created_at,'+5 hours')) AS business_date,
             coalesce(json_extract(after_json,'$.updated_at'),created_at) AS created_at,
             json_extract(after_json,'$.total')-json_extract(before_json,'$.total') AS delta
           FROM correction_audit
           WHERE json_type(before_json,'$.total')='integer'
             AND json_type(after_json,'$.total')='integer'
         )''';

  void _validateDates(String start, String end) {
    bool valid(String date) {
      final parsed = DateTime.tryParse(date);
      return date.length == 10 &&
          parsed != null &&
          parsed.toIso8601String().substring(0, 10) == date;
    }

    if (!valid(start) || !valid(end) || start.compareTo(end) > 0) {
      throw const FormatException('Report ki tareekh check karein.');
    }
  }

  Future<LiteReport> summary(String start, String end) async {
    _validateDates(start, end);
    final d = await _setup.details();
    final row = await _db
        .customSelect(
          '''WITH $_correctionEvents, adjustments AS (
           SELECT bill_id,sum(delta) AS all_delta,
             sum(CASE WHEN business_date BETWEEN ?2 AND ?3 THEN delta ELSE 0 END) AS period_delta,
             sum(CASE WHEN business_date>?3 THEN delta ELSE 0 END) AS later_delta,
             sum(CASE WHEN business_date>=?2 THEN delta ELSE 0 END) AS since_start_delta
           FROM correction_events GROUP BY bill_id
         ), dated_bills AS (
           SELECT b.id,b.customer_id,b.business_date,b.total-coalesce(a.all_delta,0) AS original_total,
             b.total-coalesce(a.later_delta,0) AS end_total,
             b.total-coalesce(a.since_start_delta,0) AS start_total,
             coalesce(a.period_delta,0) AS period_delta
           FROM bills b LEFT JOIN adjustments a ON a.bill_id=b.id
           WHERE b.shop_id=?1 AND b.status='confirmed' AND b.business_date<=?3
         ), bill_movements AS (
           SELECT bill_id,business_date,amount AS reduction FROM bill_payments WHERE shop_id=?1 AND status='confirmed' AND business_date<=?3
           UNION ALL SELECT bill_id,business_date,-amount FROM refunds WHERE shop_id=?1 AND status='confirmed' AND return_id IS NULL AND business_date<=?3
           UNION ALL SELECT bill_id,business_date,credit_offset FROM returns WHERE shop_id=?1 AND status='confirmed' AND business_date<=?3
         ), bill_reductions AS (
           SELECT bill_id,sum(reduction) AS end_reduction,
             sum(CASE WHEN business_date<?2 THEN reduction ELSE 0 END) AS start_reduction
           FROM bill_movements GROUP BY bill_id
         ), balances AS (
           SELECT b.*,b.end_total-coalesce(m.end_reduction,0) AS end_due,
             b.start_total-coalesce(m.start_reduction,0) AS start_due
           FROM dated_bills b LEFT JOIN bill_reductions m ON m.bill_id=b.id
         ), sales AS (
           SELECT count(CASE WHEN business_date>=?2 THEN 1 END) AS bill_count,
             coalesce(sum(CASE WHEN business_date>=?2 THEN original_total ELSE 0 END),0) AS original_sales,
             coalesce(sum(period_delta),0) AS correction_adjustment
           FROM dated_bills
         ), new_credit AS (
           SELECT customer_id,sum(CASE WHEN business_date>=?2 THEN max(0,end_due)
             ELSE max(0,end_due-max(0,start_due)) END) AS amount
           FROM balances WHERE customer_id IS NOT NULL AND (business_date>=?2 OR period_delta>0)
           GROUP BY customer_id
         ), customer_bill_due AS (
           SELECT customer_id,sum(end_due) AS due FROM balances WHERE customer_id IS NOT NULL GROUP BY customer_id
         ), new_due AS (
           SELECT coalesce(sum(min(n.amount,max(0,coalesce(b.due,0)
             +coalesce((SELECT sum(p.amount) FROM customer_previous_dues p
               WHERE p.shop_id=?1 AND p.customer_id=n.customer_id AND p.status='confirmed' AND p.business_date<=?3),0)
             -coalesce((SELECT sum(p.amount) FROM customer_payments p
               WHERE p.shop_id=?1 AND p.customer_id=n.customer_id AND p.status='confirmed' AND p.business_date<=?3),0)
           ))),0) AS new_due FROM new_credit n LEFT JOIN customer_bill_due b ON b.customer_id=n.customer_id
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
          variables: [Variable(d.shopId), Variable(start), Variable(end)],
        )
        .getSingle();
    return LiteReport(
      sales:
          row.read<int>('original_sales') +
          row.read<int>('correction_adjustment'),
      correctionAdjustment: row.read<int>('correction_adjustment'),
      billCount: row.read<int>('bill_count'),
      billReceived: row.read<int>('bill_received'),
      recovery: row.read<int>('recovery'),
      newDue: row.read<int>('new_due'),
      previousDueAdded: row.read<int>('previous_due'),
      returns: row.read<int>('returns_total'),
      returnCredit: row.read<int>('return_credit'),
      returnDeduction: row.read<int>('return_deduction'),
      refunds: row.read<int>('refunds'),
      expenses: row.read<int>('expenses'),
      commissionEarned: row.read<int>('commission_earned'),
      commissionPaid: row.read<int>('commission_paid'),
      cashReceived: row.read<int>('cash_received'),
      onlineReceived: row.read<int>('online_received'),
      cashPaid: row.read<int>('cash_paid'),
      onlinePaid: row.read<int>('online_paid'),
    );
  }

  static const _historyRows = '''WITH $_correctionEvents, all_adjustments AS (
           SELECT bill_id,sum(delta) AS delta FROM correction_events GROUP BY bill_id
         ) SELECT * FROM (
           SELECT b.id,'sale' AS kind,'Bill '||b.bill_number AS description,
             b.business_date,b.created_at,b.total-coalesce(a.delta,0) AS amount,NULL AS method,b.id AS bill_id
           FROM bills b LEFT JOIN all_adjustments a ON a.bill_id=b.id
           WHERE b.shop_id=?1 AND b.status='confirmed' AND b.business_date BETWEEN ?2 AND ?3
           UNION ALL
           SELECT a.id,'sale','Sale correction - '||b.bill_number,a.business_date,a.created_at,a.delta,NULL,b.id
           FROM correction_events a JOIN bills b ON b.shop_id=?1 AND b.id=a.bill_id
           WHERE a.business_date BETWEEN ?2 AND ?3 AND a.delta<>0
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
           SELECT f.id,'refund',CASE WHEN f.return_id IS NULL THEN 'Correction refund - ' ELSE 'Maal wapsi refund - ' END||b.bill_number,f.business_date,f.created_at,f.amount,f.payment_method,f.bill_id
           FROM refunds f JOIN bills b ON b.shop_id=f.shop_id AND b.id=f.bill_id
           WHERE f.shop_id=?1 AND f.status='confirmed' AND f.business_date BETWEEN ?2 AND ?3
         )''';

  Future<HistoryDaySummary> historyPeriod(
    String start,
    String end, {
    LiteTransactionType? type,
    PaymentMethod? method,
  }) async {
    _validateDates(start, end);
    final d = await _setup.details();
    final row = await _db
        .customSelect(
          '''SELECT count(*) AS entry_count,
           count(CASE WHEN kind='sale' AND description LIKE 'Bill %' THEN 1 END) AS bill_count,
           coalesce(sum(CASE WHEN kind='sale' THEN amount ELSE 0 END),0) AS sales,
           coalesce(sum(CASE WHEN kind IN ('billPayment','recovery')
             THEN amount ELSE 0 END),0) AS received,
           coalesce(sum(CASE WHEN kind IN ('expense','painterPayment','refund')
             THEN amount ELSE 0 END),0) AS paid
         FROM ($_historyRows)
         WHERE (?4='' OR kind=?4) AND (?5='' OR method=?5)''',
          variables: [
            Variable(d.shopId),
            Variable(start),
            Variable(end),
            Variable(type?.name ?? ''),
            Variable(method?.name ?? ''),
          ],
        )
        .getSingle();
    return HistoryDaySummary(
      date: '',
      count: row.read<int>('entry_count'),
      total: row.read<int>('received'),
      secondary: row.read<int>('paid'),
      sales: row.read<int>('sales'),
      billCount: row.read<int>('bill_count'),
    );
  }

  Future<List<LiteTransactionDay>> historyDays(
    String start,
    String end, {
    LiteTransactionType? type,
    PaymentMethod? method,
    String? before,
  }) async {
    _validateDates(start, end);
    final d = await _setup.details();
    final rows = await _db
        .customSelect(
          '''SELECT business_date, count(*) AS entry_count,
           count(CASE WHEN kind='sale' AND description LIKE 'Bill %' THEN 1 END) AS bill_count,
           coalesce(sum(CASE WHEN kind='sale' THEN amount ELSE 0 END),0) AS sales,
           coalesce(sum(CASE WHEN kind IN ('billPayment','recovery')
             THEN amount ELSE 0 END),0) AS received,
           coalesce(sum(CASE WHEN kind IN ('expense','painterPayment','refund')
             THEN amount ELSE 0 END),0) AS paid
         FROM ($_historyRows)
         WHERE (?4='' OR kind=?4) AND (?5='' OR method=?5)
           AND (?6='' OR business_date<?6)
         GROUP BY business_date ORDER BY business_date DESC LIMIT 31''',
          variables: [
            Variable(d.shopId),
            Variable(start),
            Variable(end),
            Variable(type?.name ?? ''),
            Variable(method?.name ?? ''),
            Variable(before ?? ''),
          ],
        )
        .get();
    return rows
        .map(
          (row) => LiteTransactionDay(
            date: row.read<String>('business_date'),
            count: row.read<int>('entry_count'),
            received: row.read<int>('received'),
            paid: row.read<int>('paid'),
            sales: row.read<int>('sales'),
            billCount: row.read<int>('bill_count'),
          ),
        )
        .toList(growable: false);
  }

  Future<List<LiteTransaction>> history(
    String start,
    String end, {
    LiteTransactionType? type,
    PaymentMethod? method,
    int offset = 0,
    int limit = 50,
  }) async {
    _validateDates(start, end);
    final d = await _setup.details();
    final rows = await _db
        .customSelect(
          '''$_historyRows WHERE (?4='' OR kind=?4) AND (?5='' OR method=?5)
         ORDER BY business_date DESC,created_at DESC,kind,id DESC LIMIT ?7 OFFSET ?6''',
          variables: [
            Variable(d.shopId),
            Variable(start),
            Variable(end),
            Variable(type?.name ?? ''),
            Variable(method?.name ?? ''),
            Variable(offset < 0 ? 0 : offset),
            Variable(limit.clamp(1, 51).toInt()),
          ],
        )
        .get();
    return rows.map((r) {
      final payment = r.readNullable<String>('method');
      return LiteTransaction(
        id: r.read<String>('id'),
        type: LiteTransactionType.values.byName(r.read<String>('kind')),
        description: r.read<String>('description'),
        date: r.read<String>('business_date'),
        createdAt: r.read<String>('created_at'),
        amount: r.read<int>('amount'),
        method: payment == null ? null : PaymentMethod.values.byName(payment),
        billId: r.readNullable<String>('bill_id'),
      );
    }).toList();
  }
}
