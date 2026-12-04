enum PaymentMethod { cash, online }

/// Actual receipts, not accounts. All amounts are integer paisa.
class LitePayment {
  const LitePayment(this.method, this.amount);

  final PaymentMethod method;
  final int amount;
}

/// Allocation of a receipt between this sale and previously outstanding udhar.
class LitePaymentAllocation {
  const LitePaymentAllocation({
    required this.sale,
    required this.recovery,
    required this.newDue,
    required this.remainingPreviousDue,
  });

  final List<LitePayment> sale;
  final List<LitePayment> recovery;
  final int newDue;
  final int remainingPreviousDue;

  int get salePaid => sale.fold(0, (sum, payment) => sum + payment.amount);
  int get recovered => recovery.fold(0, (sum, payment) => sum + payment.amount);
  int get totalReceived => salePaid + recovered;
  int get customerDue => newDue + remainingPreviousDue;
}
