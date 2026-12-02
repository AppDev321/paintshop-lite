import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart' show AppDatabase;
import '../../../core/database/database_provider.dart';
import '../../activation/data/activation_storage.dart';
import '../../activation/data/shop_setup_service.dart';
import '../models/daily_report.dart';

final reportsRepositoryProvider = Provider<ReportsRepository>(
  (ref) => ReportsRepository(
    ref.watch(databaseProvider),
    ref.watch(shopSetupProvider),
  ),
);

class ReportsRepository {
  const ReportsRepository(this.db, this.setup);

  final AppDatabase db;
  final ShopSetupService setup;

  Future<List<QueryRow>> _query(String sql, List<String> args) => db
      .customSelect(
        sql,
        variables: args.map((value) => Variable<String>(value)).toList(),
      )
      .get();

  Future<void> _verifyWorker(ActivationDetails details) async {
    final rows = await _query(
      '''SELECT w.id
         FROM local_device_state s
         JOIN shop_devices d ON d.id = s.device_id
         JOIN workers w ON w.shop_id = d.shop_id
           AND w.id = s.last_selected_worker_id
         WHERE d.shop_id = ? AND d.id = ? AND d.auth_user_id = ?
           AND d.status = 'active' AND w.status = 'active' ''',
      [details.shopId, details.deviceId, details.authUserId],
    );
    if (rows.length != 1) {
      throw StateError('Worker dobara select karein.');
    }
  }

  Future<DailyReport> summary(String startDate, String endDate) async {
    if (DateTime.tryParse(startDate) == null ||
        DateTime.tryParse(endDate) == null ||
        startDate.compareTo(endDate) > 0) {
      throw const FormatException('Report ki tareekh check karein.');
    }

    final details = await setup.details();
    await _verifyWorker(details);
    final shopId = details.shopId;
    final dates = [shopId, startDate, endDate];

    final sales = (await _query(
      '''SELECT coalesce(sum(p.total_amount), 0) AS amount,
                count(DISTINCT b.id) AS bill_count
         FROM bills b
         JOIN bill_purchases p
           ON p.shop_id = b.shop_id AND p.bill_id = b.id
         WHERE b.shop_id = ? AND b.status = 'confirmed'
           AND p.business_date BETWEEN ? AND ?''',
      dates,
    )).single;

    final billReceived = await _sum(
      '''SELECT coalesce(sum(amount), 0) AS amount
         FROM bill_payments
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''',
      dates,
    );

    final customerPayments = (await _query(
      '''SELECT
           coalesce(sum(CASE WHEN payment_type = 'recovery' THEN amount ELSE 0 END), 0) AS recovery,
           coalesce(sum(CASE WHEN payment_type = 'advance' THEN amount ELSE 0 END), 0) AS advance,
           coalesce(sum(CASE WHEN payment_type = 'advance_refund' THEN amount ELSE 0 END), 0) AS refund
         FROM customer_payments
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''',
      dates,
    )).single;

    final returns = (await _query(
      '''SELECT coalesce(sum(total_amount), 0) AS amount
         FROM returns
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''',
      dates,
    )).single;

    final refundPaid = await _sum(
      '''SELECT coalesce(sum(amount), 0) AS amount
         FROM return_settlements
         WHERE shop_id = ? AND status = 'confirmed'
           AND settlement_type IN ('cash_refund','account_refund')
           AND business_date BETWEEN ? AND ?''',
      dates,
    );

    final expenses = (await _query(
      '''SELECT coalesce(sum(amount), 0) AS amount
         FROM expenses
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''',
      dates,
    )).single;

    final expensesPaid = await _sum(
      '''SELECT coalesce(sum(p.amount), 0) AS amount
         FROM expense_payments p
         JOIN expenses e ON e.shop_id = p.shop_id AND e.id = p.expense_id
         WHERE p.shop_id = ? AND p.status = 'confirmed'
           AND p.business_date <= ?
           AND e.business_date BETWEEN ? AND ?
           AND e.status = 'confirmed' ''',
      [shopId, endDate, startDate, endDate],
    );

    final painterCommission = await _sum(
      '''SELECT coalesce(sum(amount), 0) AS amount
         FROM painter_commissions
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''',
      dates,
    );

    final painterPayments = (await _query(
      '''SELECT
           coalesce(sum(CASE WHEN payment_type IN ('payment','advance') THEN amount ELSE 0 END), 0) AS paid,
           coalesce(sum(CASE WHEN payment_type = 'recovery' THEN amount ELSE 0 END), 0) AS recovery
         FROM painter_payments
         WHERE shop_id = ? AND status = 'confirmed'
           AND business_date BETWEEN ? AND ?''',
      dates,
    )).single;

    return DailyReport(
      startDate: startDate,
      endDate: endDate,
      billCount: sales.read<int>('bill_count'),
      sales: sales.read<int>('amount'),
      billReceived: billReceived,
      customerRecovery: customerPayments.read<int>('recovery'),
      customerAdvance: customerPayments.read<int>('advance'),
      customerRefund: customerPayments.read<int>('refund'),
      returnTotal: returns.read<int>('amount'),
      refundPaid: refundPaid,
      expenses: expenses.read<int>('amount'),
      expensesPaid: expensesPaid,
      painterCommission: painterCommission,
      painterPaid: painterPayments.read<int>('paid'),
      painterRecovery: painterPayments.read<int>('recovery'),
    );
  }

  Future<int> _sum(String sql, List<String> args) async {
    final rows = await _query(sql, args);
    return rows.single.read<int>('amount');
  }
}
