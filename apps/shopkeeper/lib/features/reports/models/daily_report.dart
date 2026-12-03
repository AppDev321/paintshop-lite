import 'report_cash_label.dart';

class CashMovement {
  const CashMovement(this.type, this.person, this.amount);
  final String type, person;
  final int amount;
}

class AccountDailyReport {
  const AccountDailyReport({
    required this.id,
    required this.name,
    required this.category,
    required this.opening,
    required this.incoming,
    required this.outgoing,
    required this.expected,
    required this.actualClosing,
    required this.hasOpening,
    required this.hasClosing,
    required this.ledgerBalance,
    required this.fullIncoming,
    required this.fullOutgoing,
  });

  final String id, name, category;
  final int opening, incoming, outgoing, expected, actualClosing;
  final bool hasOpening, hasClosing;
  final int ledgerBalance, fullIncoming, fullOutgoing;
  int get difference => hasClosing ? actualClosing - expected : 0;
}

class PainterDailyReport {
  const PainterDailyReport({
    required this.id,
    required this.name,
    required this.billCount,
    required this.commission,
    required this.paid,
    required this.recovery,
  });

  final String id, name;
  final int billCount, commission, paid, recovery;
  int get balance => commission - paid - recovery;
}

class WorkerFundsReport {
  const WorkerFundsReport({
    required this.id,
    required this.accountId,
    required this.name,
    required this.active,
    required this.balance,
    required this.incoming,
    required this.outgoing,
  });

  final String id, accountId, name;
  final bool active;
  final int balance, incoming, outgoing;
}

class WorkerLedgerEntry {
  const WorkerLedgerEntry({
    required this.date,
    required this.description,
    required this.incoming,
    required this.outgoing,
    required this.type,
    required this.canCorrect,
    required this.worker,
    required this.counterpart,
    required this.runningBalance,
    this.sourceId,
  });
  final String date, description, type, worker, counterpart;
  final int runningBalance;
  final String? sourceId;
  final bool canCorrect;
  final int incoming, outgoing;
}

class ExpenseLineReport {
  const ExpenseLineReport({
    required this.date,
    required this.name,
    required this.category,
    required this.amount,
    required this.paid,
    required this.cancelled,
    required this.notes,
    required this.accrued,
    required this.outstanding,
  });
  final String date, name, category, notes;
  final int amount, paid, accrued, outstanding;
  final bool cancelled;
  int get pending => cancelled ? 0 : outstanding;
}

class CorrectionReport {
  const CorrectionReport({
    required this.date,
    required this.action,
    required this.entity,
    required this.worker,
    required this.reason,
  });
  final String date, action, entity, worker, reason;
}

class ExpenseCategoryReport {
  const ExpenseCategoryReport({
    required this.name,
    required this.amount,
    required this.paid,
    required this.outstanding,
  });
  final String name;
  final int amount, paid, outstanding;
  int get pending => outstanding;
}

class SyncReportStatus {
  const SyncReportStatus({
    required this.pending,
    required this.failed,
    required this.conflicts,
    required this.lastSyncedAt,
  });

  final int pending, failed, conflicts;
  final String? lastSyncedAt;
  bool get stale {
    if (lastSyncedAt == null) return false;
    final last = DateTime.tryParse(lastSyncedAt!);
    return last != null &&
        DateTime.now().toUtc().difference(last.toUtc()) >
            const Duration(hours: 24);
  }

  bool get incomplete => pending > 0 || failed > 0 || conflicts > 0 || stale;
}

class DailyReport {
  DailyReport({
    required this.startDate,
    required this.endDate,
    required this.billCount,
    required this.sales,
    required this.billReceived,
    this.newCredit = 0,
    this.advanceApplied = 0,
    required this.customerRecovery,
    required this.customerAdvance,
    required this.customerRefund,
    required this.returnTotal,
    required this.refundPaid,
    required this.expenses,
    required this.expensesPaid,
    required this.painterCommission,
    required this.painterPaid,
    required this.painterRecovery,
    required this.ownerContribution,
    required this.ownerWithdrawal,
    required this.otherPayments,
    required this.transfers,
    required this.workerSettlements,
    required this.accounts,
    required this.painters,
    required this.workers,
    required this.expenseCategories,
    required this.corrections,
    required this.sync,
    required this.cashMovements,
    required this.businessOpening,
    required this.businessBalance,
    required this.returnOffset,
  });

  final String startDate, endDate;
  final int billCount, sales, billReceived, customerRecovery;
  final int newCredit, advanceApplied;
  final int customerAdvance, customerRefund, returnTotal, refundPaid;
  final int expenses, expensesPaid, painterCommission, painterPaid;
  final int painterRecovery, ownerContribution, ownerWithdrawal;
  final int otherPayments, transfers, workerSettlements;
  final List<AccountDailyReport> accounts;
  final List<PainterDailyReport> painters;
  final List<WorkerFundsReport> workers;
  final List<ExpenseCategoryReport> expenseCategories;
  final List<CorrectionReport> corrections;
  final SyncReportStatus sync;
  final List<CashMovement> cashMovements;
  final int businessOpening, businessBalance, returnOffset;
  late final int cashIn = cashMovements
      .where((m) => m.amount > 0)
      .fold(0, (sum, m) => sum + m.amount);
  late final int cashOut = cashMovements
      .where((m) => m.amount < 0)
      .fold(0, (sum, m) => sum - m.amount);

  late final int expensesPending = expenseCategories.fold<int>(
    0,
    (sum, row) => sum + row.pending,
  );
  late final int openingChange =
      businessBalance - businessOpening - cashIn + cashOut;
  late final int workerCash = workers.fold<int>(0, (sum, w) => sum + w.balance);
  late final bool hasOpening =
      accounts.isNotEmpty && accounts.every((a) => a.hasOpening);
  late final bool hasClosing =
      accounts.isNotEmpty && accounts.every((a) => a.hasClosing);
  late final Map<String, int> incomingGroups = _groups(true);
  late final Map<String, int> outgoingGroups = _groups(false);

  Map<String, int> _groups(bool incoming) {
    final result = <String, int>{};
    for (final movement in cashMovements) {
      if (incoming ? movement.amount <= 0 : movement.amount >= 0) continue;
      final name = reportCashLabel(movement.type);
      final label = movement.person.isEmpty
          ? name
          : '$name · ${movement.person}';
      result.update(
        label,
        (value) => value + movement.amount.abs(),
        ifAbsent: () => movement.amount.abs(),
      );
    }
    return Map.unmodifiable(result);
  }
}
