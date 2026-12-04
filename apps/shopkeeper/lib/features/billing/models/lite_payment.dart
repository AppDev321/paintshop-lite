enum PaymentMethod { cash, online }

class LitePayment {
  const LitePayment(this.method, this.amount);

  final PaymentMethod method;
  final int amount;
}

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

class LiteBillPaymentInput {
  const LiteBillPaymentInput({
    required this.receipts,
    required this.discount,
    this.customerId,
    this.commissions=const {},
  });

  final List<LitePayment> receipts;
  final int discount;
  final String? customerId;
  final Map<String,int> commissions;
}
