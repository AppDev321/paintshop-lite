import '../../products/models/product_item.dart';

class BillLine {
  const BillLine({
    required this.product,
    required this.quantity,
    required this.rate,
    this.itemId,
  });

  final String? itemId;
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
    this.previousDue,
    this.oldRecovery = 0,
    this.cancelled = false,
  });

  final String id;
  final String number;
  final String date;
  final String customer;
  final int total;
  final int paid;

  final DateTime? confirmedAt;
  final String customerPhone;
  final int? previousDue;
  final int oldRecovery;
  final bool cancelled;
  int get totalReceived => paid + oldRecovery;
  int? get customerDue => cancelled || previousDue == null
      ? null
      : previousDue! - oldRecovery + due;

  int get due => cancelled ? 0 : total - paid;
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
    this.commissions = const [],
    this.customerCurrentDue,
    this.version = 1,
    this.corrections = const [],
    this.returns = const [],
  });

  final int version;
  final int? customerCurrentDue;
  final BillSummary summary;
  final String shop;
  final String worker;
  final String phone;
  final List<BillLine> lines;
  final List<ReceiptPayment> payments;
  final List<ReceiptCommission> commissions;
  final int subtotal;
  final int discount;
  final List<ReceiptCorrection> corrections;
  final List<ReceiptReturn> returns;

  int? get originalTotal => corrections.isEmpty
      ? summary.total : corrections.first.beforeTotal;
  int get returnedValue => returns.fold(0, (sum, r) => sum + r.total);
  int get returnRefund => returns.fold(0, (sum, r) => sum + r.refund);
  int get returnCredit => returns.fold(0, (sum, r) => sum + r.credit);
  int get returnDeduction => returnedValue - returnRefund - returnCredit;
  int get finalSale => summary.total - returnedValue + returnDeduction;
  int get netBillReceived => summary.paid - returnRefund;
  int get billDueAfterReturn =>
      (summary.due - returnCredit).clamp(0, 99999999999).toInt();
}

String receiptQuantity(int milli) {
  final fraction = (milli % 1000).toString().padLeft(3, '0');
  return milli % 1000 == 0
      ? '${milli ~/ 1000}'
      : '${milli ~/ 1000}.${fraction.replaceFirst(RegExp(r'0+$'), '')}';
}

String receiptHistoryTime(String value) {
  final time = DateTime.tryParse(value);
  if (time == null) return value;
  final pkt = time.toUtc().add(const Duration(hours: 5));
  return pkt.toIso8601String().substring(0, 16).replaceFirst('T', ' ') + ' PKT';
}

class ReceiptCorrectionItem {
  const ReceiptCorrectionItem(this.name, this.unit, this.quantity, this.rate);
  final String name, unit;
  final int quantity, rate;
}

class ReceiptCorrection {
  const ReceiptCorrection({
    required this.date,
    required this.reason,
    this.beforeTotal,
    this.afterTotal,
    this.beforeItems = const [],
    this.afterItems = const [],
    this.additional = 0,
    this.refund = 0,
  });
  final String date, reason;
  final int? beforeTotal, afterTotal;
  final List<ReceiptCorrectionItem> beforeItems, afterItems;
  final int additional, refund;
}

class ReceiptReturnedItem {
  const ReceiptReturnedItem(this.id, this.name, this.unit, this.sold, this.quantity, this.amount);
  final String id, name, unit;
  final int sold, quantity, amount;
}

class ReceiptReturn {
  const ReceiptReturn({
    required this.reference,
    required this.date,
    required this.reason,
    required this.total,
    required this.credit,
    required this.refund,
    required this.items,
    this.createdAt,
  });
  final String? createdAt;
  final String reference, date, reason;
  final int total, credit, refund;
  final List<ReceiptReturnedItem> items;
  int get deduction => total - credit - refund;
}

class ReceiptPayment {
  const ReceiptPayment(this.method, this.amount, this.status, {this.createdAt});

  final String? createdAt;

  final String method;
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

class BillPainter {
  const BillPainter(this.id, this.name, this.phone);

  final String id;
  final String name;
  final String phone;
}

class PainterCommissionInput {
  const PainterCommissionInput({
    this.painterId,
    required this.name,
    required this.phone,
    required this.amount,
  });

  final String? painterId;
  final String name;
  final String phone;
  final int amount;
}

class ReceiptCommission {
  const ReceiptCommission(this.name, this.amount);
  final String name;
  final int amount;
}
