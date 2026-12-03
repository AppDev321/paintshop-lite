import 'bill.dart';

String billDateTime(BillSummary bill) {
  final timestamp = bill.confirmedAt;
  if (timestamp == null) {
    return bill.date;
  }
  final date = timestamp.toUtc().add(const Duration(hours: 5));
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  final period = date.hour < 12 ? 'AM' : 'PM';
  return '${date.day} ${months[date.month - 1]} ${date.year} · $hour:$minute $period';
}
