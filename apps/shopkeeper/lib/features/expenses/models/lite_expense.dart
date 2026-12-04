import '../../billing/models/lite_payment.dart';

class LiteExpense {
  const LiteExpense({
    required this.id,
    required this.description,
    required this.date,
    required this.amount,
    required this.method,
    required this.version,
    required this.cancelled,
    this.createdAt,
  });

  final String? createdAt;

  final String id, description, date;
  final int amount, version;
  final PaymentMethod method;
  final bool cancelled;
}

class LiteExpensePeriod {
  const LiteExpensePeriod(this.cash, this.online);

  final int cash, online;
  int get total => cash + online;
}
