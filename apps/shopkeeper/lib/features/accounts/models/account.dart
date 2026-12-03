class Account {
  const Account({
    required this.id,
    required this.name,
    required this.category,
    required this.active,
    required this.balance,
  });

  final String id;
  final String name;
  final String category;
  final bool active;
  final int balance;

  bool get isPersonal => category == 'personal';
  bool get canRemove =>
      balance == 0 && (category == 'bank' || category == 'wallet');
  bool get canManage => active && (category == 'bank' || category == 'wallet');
}

class AccountTransaction {
  const AccountTransaction({
    required this.id,
    required this.description,
    required this.businessDate,
    required this.amount,
    required this.createdAt,
    required this.worker,
    required this.counterpart,
    required this.reason,
    required this.runningBalance,
    this.kind = '',
    this.sourceId,
    this.saleNumber = '',
    this.person = '',
    this.expenseName = '',
    this.categoryName = '',
    this.sourceNote = '',
    this.sourceTotal,
  });

  final String id;
  final String description;
  final String businessDate;
  final int amount, runningBalance;
  final String createdAt, worker, counterpart, reason;
  final String kind, saleNumber, person, expenseName, categoryName, sourceNote;
  final String? sourceId;
  final int? sourceTotal;
  String get title => expenseName.isNotEmpty
      ? expenseName
      : description.replaceFirst('Bill ', 'Sale ');
  String get typeLabel => switch (kind) {
    'bill_sale' || 'bill_payment' => 'Sale',
    'expense_payment' => 'Kharcha',
    'return_refund' || 'return_refund_payment' => 'Maal wapsi',
    _ =>
      kind.startsWith('painter_')
          ? 'Painter'
          : kind.startsWith('customer_')
          ? 'Customer'
          : 'Raqam',
  };
}

class AccountPeriod {
  const AccountPeriod(this.opening, this.incoming, this.outgoing, this.closing);
  final int opening, incoming, outgoing, closing;
  int get openingChange => closing - opening - incoming + outgoing;
}

class AccountMovementGroup {
  const AccountMovementGroup(
    this.kind,
    this.incoming,
    this.outgoing,
    this.count,
  );
  final String kind;
  final int incoming, outgoing, count;
  String get label => switch (kind) {
    'sales' => 'Sales ki payment',
    'expenses' => 'Kharchay',
    'returns' => 'Maal wapsi',
    'customers' => 'Customer hisaab',
    'painters' => 'Painter hisaab',
    'transfers' => 'Raqam transfer',
    'adjustments' => 'Balance adjustment',
    'opening' => 'Opening balance',
    'owner' => 'Malik ki raqam',
    _ => 'Doosri raqam',
  };
}
