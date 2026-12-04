class KhataPerson {
  const KhataPerson(
    this.id,
    this.name,
    this.phone,
    this.balance,
    this.advance, {
    this.pendingBills = 0,
    this.earned = 0,
    this.paid = 0,
  });
  final String id;
  final String name;
  final String phone;
  final int balance;
  final int advance;
  final int pendingBills;
  final int earned, paid;
}

class KhataEntry {
  const KhataEntry(
    this.label,
    this.date,
    this.amount,
    this.billId, {
    this.billPaid,
  });
  final String label;
  final String date;
  final int amount;
  final String? billId;
  final int? billPaid;
}

class KhataMovement {
  const KhataMovement(this.account, this.amount, this.advance, this.notes);
  final String account;
  final int amount;
  final bool advance;
  final String notes;
}

class PainterBalance {
  const PainterBalance({
    required this.id,
    required this.name,
    required this.phone,
    required this.earned,
    required this.paid,
  });

  final String id, name, phone;
  final int earned, paid;
  int get remaining => earned - paid;
}
