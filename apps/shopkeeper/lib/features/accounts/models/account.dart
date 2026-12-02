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
  bool get canManage => active && (category == 'bank' || category == 'wallet');
}

class AccountTransaction {
  const AccountTransaction({
    required this.id,
    required this.description,
    required this.businessDate,
    required this.amount,
  });

  final String id;
  final String description;
  final String businessDate;
  final int amount;
}
