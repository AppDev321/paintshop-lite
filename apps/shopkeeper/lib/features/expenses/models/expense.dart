class Expense {
  const Expense(
    this.id,
    this.name,
    this.date,
    this.amount,
    this.paid,
    this.cancelled,
    this.category,
    this.notes,
  );
  final String id, name, date, category, notes;
  final int amount, paid;
  final bool cancelled;
  int get due => amount - paid;
}

class ExpenseInput {
  const ExpenseInput(
    this.name,
    this.date,
    this.amount,
    this.paid,
    this.account,
    this.category,
    this.notes,
  );
  final String name, date, category, notes;
  final int amount, paid;
  final String? account;
}
