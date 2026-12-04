import '../../billing/models/lite_payment.dart';

enum LiteTransactionType {
  sale, billPayment, recovery, previousDue, commission, painterPayment,
  expense, returned, refund,
}

class LiteReport {
  const LiteReport({
    required this.sales,
    this.correctionAdjustment = 0,
    required this.billCount,
    required this.billReceived,
    required this.recovery,
    required this.newDue,
    required this.previousDueAdded,
    required this.returns,
    required this.returnCredit,
    this.returnDeduction = 0,
    required this.refunds,
    required this.expenses,
    required this.commissionEarned,
    required this.commissionPaid,
    required this.cashReceived,
    required this.onlineReceived,
    required this.cashPaid,
    required this.onlinePaid,
  });

  final int sales, billCount, billReceived, recovery, newDue, previousDueAdded;
  final int returns, returnCredit, refunds, expenses, commissionEarned, commissionPaid;
  final int cashReceived, onlineReceived, cashPaid, onlinePaid;

  final int returnDeduction, correctionAdjustment;
  int get originalSales => sales - correctionAdjustment;
  int get netSales => sales - returns + returnDeduction;
  int get received => billReceived + recovery;
  int get paid => expenses + commissionPaid + refunds;
  int get netMoneyMovement => received - paid;
}

class LiteTransaction {
  const LiteTransaction({
    required this.id,
    required this.type,
    required this.description,
    required this.date,
    required this.createdAt,
    required this.amount,
    this.method,
    this.billId,
  });

  final String id, description, date, createdAt;
  final LiteTransactionType type;
  final int amount;
  final PaymentMethod? method;
  final String? billId;
}

class LiteTransactionDay {
  const LiteTransactionDay({
    required this.date,
    required this.count,
    required this.received,
    required this.paid,
    required this.sales,
    required this.billCount,
  });

  final String date;
  final int count, received, paid, sales, billCount;
}
