import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../billing/data/billing_repository.dart';
import '../../billing/models/bill.dart';
import '../data/reports_repository.dart';
import '../models/daily_report.dart';
import '../use_cases/report_pdf.dart';

final reportsControllerProvider = Provider<ReportsController>(
  (ref) => ReportsController(
    ref.watch(reportsRepositoryProvider),
    ref.watch(billingRepositoryProvider),
  ),
);

class ReportsController {
  ReportsController(this._reports, this._billing);
  final ReportsRepository _reports;
  final BillingRepository _billing;

  Future<DailyReport> load(String start, String end) async {
    final report = await _reports.summary(start, end);
    // Compute once after loading, not on every widget rebuild.
    report.cashIn;
    report.cashOut;
    report.expensesPending;
    report.openingChange;
    report.workerCash;
    report.hasOpening;
    report.hasClosing;
    report.incomingGroups;
    report.outgoingGroups;
    return report;
  }

  Future<void> printReport(DailyReport report, {bool detailed = false}) =>
      ReportPdf(_reports).printReport(report, detailed: detailed);
  Future<void> shareReport(DailyReport report, {bool detailed = false}) =>
      ReportPdf(_reports).shareReport(report, detailed: detailed);

  Future<({List<BillAccount> accounts, int workers})> opening() async {
    var accounts = await _billing.openingAccounts();
    if (accounts.isEmpty) accounts = await _billing.openingAccounts(edit: true);
    final workers = await _billing.workerOpeningBalance();
    return (accounts: accounts, workers: workers);
  }

  Future<void> saveOpening(
    Map<String, int> amounts,
    String reason,
    Map<String, int> versions,
  ) => _billing.openDay(amounts, reason: reason, versions: versions);

  Future<void> close(Map<String, int> balances, int withdrawal) =>
      _reports.saveClosings(balances, withdrawal: withdrawal);

  Future<void> otherPayment(String accountId, int amount, String reason) =>
      _reports.recordOtherPayment(
        accountId: accountId,
        amount: amount,
        reason: reason,
      );

  Future<void> settleWorker({
    required String workerId,
    required String shopAccountId,
    required int amount,
    required bool payWorker,
    required bool allowAdvance,
  }) => _reports.settleWorker(
    workerId: workerId,
    shopAccountId: shopAccountId,
    amount: amount,
    payWorker: payWorker,
    allowAdvance: allowAdvance,
  );

  Future<List<WorkerLedgerEntry>> workerHistory(String id) =>
      _reports.workerHistory(id);

  Future<void> correctWorkerSettlement(String id) => _reports
      .cancelWorkerSettlement(id, 'Worker settlement history se correction');

  Future<List<String>> historyDays(
    String start,
    String end, {
    String before = '',
  }) => _reports.historyDays(start, end, before: before);
}
