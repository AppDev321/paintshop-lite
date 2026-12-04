class HistoryDaySummary {
  const HistoryDaySummary({
    required this.date,
    required this.count,
    required this.total,
    this.secondary,
  });

  final String date;
  final int count, total;
  final int? secondary;
}
