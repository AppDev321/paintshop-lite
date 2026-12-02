class DailyReport {
  const DailyReport({
    required this.startDate,
    required this.endDate,
    required this.billCount,
    required this.sales,
    required this.billReceived,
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
  });

  final String startDate, endDate;
  final int billCount, sales, billReceived, customerRecovery;
  final int customerAdvance, customerRefund, returnTotal, refundPaid;
  final int expenses, expensesPaid, painterCommission, painterPaid;
  final int painterRecovery;

  int get expensesPending => (expenses - expensesPaid).clamp(0, expenses);
}
