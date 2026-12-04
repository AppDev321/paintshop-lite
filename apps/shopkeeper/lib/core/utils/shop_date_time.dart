String shopDateTime(String? timestamp, {String? businessDate}) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  String day(DateTime value) =>
      '${value.day} ${months[value.month - 1]} ${value.year}';
  final parsed = timestamp == null ? null : DateTime.tryParse(timestamp);
  final business = businessDate == null ? null : DateTime.tryParse(businessDate);
  if (parsed == null || timestamp!.length == 10) {
    final date = business ?? parsed;
    return date == null ? (businessDate ?? 'Tareekh darj nahi') : day(date);
  }
  final date = parsed.toUtc().add(const Duration(hours: 5));
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  final clock = '$hour:$minute ${date.hour < 12 ? 'AM' : 'PM'}';
  final actual = '${day(date)} · $clock';
  if (business != null &&
      (business.year != date.year || business.month != date.month ||
       business.day != date.day)) {
    return '${day(business)} · Darj: $actual';
  }
  return actual;
}
