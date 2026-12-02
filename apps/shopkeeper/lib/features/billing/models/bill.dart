import '../../products/models/product_item.dart';

class BillLine {
  const BillLine({
    required this.product,
    required this.quantity,
    required this.rate,
  });

  final ProductItem product;
  final int quantity;
  final int rate;

  int get total => (quantity * rate + 500) ~/ 1000;

  static int parseQuantity(String text) {
    final value = text.trim();
    if (!RegExp(r'^\d{1,6}(\.\d{1,3})?$').hasMatch(value)) {
      throw const FormatException('Sahi quantity likhein.');
    }
    final parts = value.split('.');
    final result =
        int.parse(parts.first) * 1000 +
        (parts.length == 2 ? int.parse(parts.last.padRight(3, '0')) : 0);
    if (result <= 0) {
      throw const FormatException('Quantity zero se zyada honi chahiye.');
    }
    return result;
  }

  String get quantityText {
    final fraction = (quantity % 1000).toString().padLeft(3, '0');
    return quantity % 1000 == 0
        ? '${quantity ~/ 1000}'
        : '${quantity ~/ 1000}.${fraction.replaceFirst(RegExp(r'0+$'), '')}';
  }
}

class BillAccount {
  const BillAccount(this.id, this.name, this.defaultCash);

  final String id;
  final String name;
  final bool defaultCash;
}

class BillPaymentOptions {
  const BillPaymentOptions(this.accounts, this.missingOpenings);

  final List<BillAccount> accounts;
  final List<BillAccount> missingOpenings;
}

class BillPaymentInput {
  const BillPaymentInput({
    required this.accountId,
    required this.paid,
    this.extraPayments = const [],
    required this.discount,
    required this.customerName,
    required this.customerPhone,
  });

  final String? accountId;
  final int paid;
  final List<BillPaymentPart> extraPayments;

  int get primaryAmount =>
      paid - extraPayments.fold<int>(0, (sum, p) => sum + p.amount);

  List<BillPaymentPart> get payments => [
    if (primaryAmount > 0 && accountId != null)
      BillPaymentPart(accountId!, primaryAmount),
    ...extraPayments,
  ];
  final int discount;
  final String customerName;
  final String customerPhone;
}

class BillPaymentPart {
  const BillPaymentPart(this.accountId, this.amount);

  final String accountId;
  final int amount;
}

class BillSummary {
  const BillSummary({
    required this.id,
    required this.number,
    required this.date,
    required this.customer,
    required this.total,
    required this.paid,
    this.confirmedAt,
    this.customerPhone = '',
  });

  final String id;
  final String number;
  final String date;
  final String customer;
  final int total;
  final int paid;

  final DateTime? confirmedAt;
  final String customerPhone;

  int get due => total - paid;
}

class BillReceipt {
  const BillReceipt({
    required this.summary,
    required this.shop,
    required this.worker,
    required this.phone,
    required this.lines,
    required this.payments,
    required this.subtotal,
    required this.discount,
  });

  final BillSummary summary;
  final String shop;
  final String worker;
  final String phone;
  final List<BillLine> lines;
  final List<ReceiptPayment> payments;
  final int subtotal;
  final int discount;
}

class ReceiptPayment {
  const ReceiptPayment(this.account, this.amount, this.status);

  final String account;
  final int amount;
  final String status;
}

class HeldBill {
  const HeldBill(this.id, this.date, this.total, this.lines);

  final String id;
  final String date;
  final int total;
  final List<BillLine> lines;
}

class HeldBillSummary {
  const HeldBillSummary({
    required this.id,
    required this.updatedAt,
    required this.total,
    required this.itemCount,
    required this.firstItem,
  });

  final String id;
  final DateTime updatedAt;
  final int total;
  final int itemCount;
  final String firstItem;
}
