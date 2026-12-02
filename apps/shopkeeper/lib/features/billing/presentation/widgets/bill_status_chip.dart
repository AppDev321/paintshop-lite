import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../models/bill.dart';

class BillStatusChip extends StatelessWidget {
  const BillStatusChip({super.key, required this.bill});

  final BillSummary bill;

  @override
  Widget build(BuildContext context) {
    final (label, background, foreground) = bill.due <= 0
        ? ('Paid', const Color(0xFFE8F5E9), const Color(0xFF166534))
        : bill.paid == 0
        ? ('Udhaar', const Color(0xFFFDECEC), const Color(0xFFB91C1C))
        : ('Partial', const Color(0xFFFFF4E5), const Color(0xFF92400E));
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: foreground, fontWeight: FontWeight.w700),
      ),
    );
  }
}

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
