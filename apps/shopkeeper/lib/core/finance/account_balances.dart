import 'package:drift/drift.dart';

import '../database/app_database.dart' show AppDatabase;

class AccountBalances {
  AccountBalances(this.db);
  final AppDatabase db;

  // The saved opening is a snapshot, not an extra cash movement.
  Future<List<QueryRow>> period(String shopId, String start, String end) => db
      .customSelect(
        '''WITH params AS (
          SELECT ? AS shop, ? AS first_day, ? AS last_day
        ), snapshots AS (
          SELECT a.*, w.role AS worker_role, p.first_day, p.last_day,
            (SELECT o.id FROM daily_openings o
              WHERE o.shop_id=a.shop_id AND o.account_id=a.id
                AND p.first_day<>'' AND o.business_date<=p.first_day
              ORDER BY o.business_date DESC LIMIT 1) AS first_id,
            (SELECT o.id FROM daily_openings o
              WHERE o.shop_id=a.shop_id AND o.account_id=a.id
                AND (p.last_day='' OR o.business_date<=p.last_day)
              ORDER BY o.business_date DESC LIMIT 1) AS last_id
          FROM accounts a CROSS JOIN params p
          LEFT JOIN workers w ON w.shop_id=a.shop_id AND w.id=a.worker_id
          WHERE a.shop_id=p.shop AND a.account_category<>'system'
        ), totals AS (
          SELECT a.id,a.name,a.account_category,a.is_active,a.worker_role,a.version,
            CASE WHEN f.business_date=a.first_day THEN 1 ELSE 0 END AS has_opening,
            coalesce(f.actual_amount,0) + coalesce(sum(CASE
              WHEN t.business_date<a.first_day AND
                (f.id IS NULL OR t.business_date>f.business_date OR
                  (t.business_date=f.business_date AND t.created_at>f.created_at))
              THEN l.debit_amount-l.credit_amount ELSE 0 END),0) AS opening,
            coalesce(sum(CASE WHEN t.id IS NOT NULL AND
              (a.first_day='' OR t.business_date>=a.first_day)
              AND (f.id IS NULL OR f.business_date<>a.first_day OR
                t.business_date>f.business_date OR t.created_at>f.created_at)
              THEN l.debit_amount ELSE 0 END),0) AS incoming,
            coalesce(sum(CASE WHEN t.id IS NOT NULL AND
              (a.first_day='' OR t.business_date>=a.first_day)
              AND (f.id IS NULL OR f.business_date<>a.first_day OR
                t.business_date>f.business_date OR t.created_at>f.created_at)
              THEN l.credit_amount ELSE 0 END),0) AS outgoing,
            coalesce(z.actual_amount,0) + coalesce(sum(CASE
              WHEN t.id IS NOT NULL AND (z.id IS NULL OR
                t.business_date>z.business_date OR
                (t.business_date=z.business_date AND t.created_at>z.created_at))
              THEN l.debit_amount-l.credit_amount ELSE 0 END),0) AS closing,
            coalesce(c.actual_amount,0) AS actual_closing,
            CASE WHEN c.id IS NULL THEN 0 ELSE 1 END AS has_closing
          FROM snapshots a
          LEFT JOIN daily_openings f ON f.shop_id=a.shop_id AND f.id=a.first_id
          LEFT JOIN daily_openings z ON z.shop_id=a.shop_id AND z.id=a.last_id
          LEFT JOIN daily_closings c ON c.shop_id=a.shop_id AND c.account_id=a.id
            AND c.business_date=a.last_day
          LEFT JOIN ledger_entries l ON l.shop_id=a.shop_id AND l.account_id=a.id
          LEFT JOIN financial_transactions t ON t.shop_id=l.shop_id AND t.id=l.transaction_id
            AND (a.last_day='' OR t.business_date<=a.last_day)
            AND t.transaction_type<>'daily_opening_reconcile'
          GROUP BY a.id
        ) SELECT *, closing AS balance FROM totals
        ORDER BY is_active DESC,name COLLATE NOCASE''',
        variables: [
          Variable<String>(shopId),
          Variable<String>(start),
          Variable<String>(end),
        ],
      )
      .get();
}
