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

class ExpensePayment {
  const ExpensePayment(
    this.amount,
    this.date,
    this.createdAt,
    this.account,
    this.worker,
  );
  final int amount;
  final String date, createdAt, account, worker;
}

class ExpenseEdit {
  const ExpenseEdit(
    this.before,
    this.after,
    this.oldName,
    this.newName,
    this.createdAt,
    this.worker,
  );
  final int? before, after;
  final String oldName, newName, createdAt, worker;
}

class ExpenseHistory {
  const ExpenseHistory(this.expense, this.payments, this.edits);
  final Expense expense;
  final List<ExpensePayment> payments;
  final List<ExpenseEdit> edits;
}

class ExpensePeriod {
  const ExpensePeriod(this.total, this.paid, this.oldPaid, this.due);
  final int total, paid, oldPaid, due;
}
