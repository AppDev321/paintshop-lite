class TransferRecord {
  const TransferRecord({
    required this.id,
    required this.from,
    required this.to,
    required this.fromName,
    required this.toName,
    required this.amount,
    required this.notes,
    required this.date,
    required this.cancelled,
    required this.version,
  });

  final String id;
  final String from;
  final String to;
  final String fromName;
  final String toName;
  final int amount;
  final String notes;
  final String date;
  final bool cancelled;
  final int version;
}
