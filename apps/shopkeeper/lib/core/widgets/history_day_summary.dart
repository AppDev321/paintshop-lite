class HistoryDaySummary {
  const HistoryDaySummary({
    required this.date,
    required this.count,
    required this.total,
    this.secondary,
    this.sales,
    this.billCount,
    this.extraAmount,
  });

  final String date;
  final int count, total;
  final int? secondary, sales, billCount, extraAmount;
}
