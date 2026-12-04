import '../../billing/models/lite_payment.dart';

class ReturnableItem {
  const ReturnableItem(
    this.id,
    this.name,
    this.unit,
    this.quantity,
    this.rate,
    this.remainingAmount,
  );
  final String id, name, unit;
  final int quantity, rate, remainingAmount;

  int amountFor(int value) {
    if(value<=0 || value>quantity)throw const FormatException('Wapsi ki tadaad check karein.');
    return (BigInt.from(remainingAmount)*BigInt.from(value)~/BigInt.from(quantity)).toInt();
  }
}

class ReturnLine {
  const ReturnLine(
    this.itemId,
    this.name,
    this.unit,
    this.quantity,
    this.amount, {
    this.partial = false,
  });
  final String? itemId;
  final String name, unit;
  final int quantity, amount;
  final bool partial;
}

class ReturnInput {
  const ReturnInput(
    this.billId,
    this.lines,
    this.reason,
    this.offset,
    this.refund,
    this.account, {
    this.commissions = const {},
  });
  final Map<String, int> commissions;
  final String? billId, account;
  final List<ReturnLine> lines;
  final String reason;
  final int offset, refund;
}

class ReturnRecord {
  const ReturnRecord(
    this.id,
    this.billId,
    this.number,
    this.date,
    this.reason,
    this.total,
    this.offset,
    this.refund,
    this.pending,
  );
  final String id, number, date, reason;
  final String? billId;
  final int total, offset, refund, pending;

  String get displayReference =>
      'WAP-${date.replaceAll('-', '')}-${id.replaceAll('-', '').substring(0, 6).toUpperCase()}';
}

class ReturnCommission {
  const ReturnCommission(this.id, this.name, this.available);
  final String id, name;
  final int available;
}

class LiteReturnInput {
  const LiteReturnInput(this.billId,this.quantities,this.creditOffset,this.refunds,this.reason);
  final String billId,reason;
  final Map<String,int> quantities;
  final int creditOffset;
  final List<LitePayment> refunds;
}
