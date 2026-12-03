import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../billing/models/bill.dart';
import '../../../billing/presentation/widgets/bill_status_chip.dart';
import '../../models/return_record.dart';

class ReturnBillPicker extends StatefulWidget {
  const ReturnBillPicker({required this.search});
  final Future<List<BillSummary>> Function(String) search;
  @override
  State<ReturnBillPicker> createState() => _ReturnBillPickerState();
}

class _ReturnBillPickerState extends State<ReturnBillPicker> {
  late Future<List<BillSummary>> _future = widget.search('');
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppTextField(
        label: 'Sale no., naam ya mobile',
        prefixIcon: LucideIcons.search,
        onChanged: (v) {
          final future = widget.search(v);
          setState(() {
            _future = future;
          });
        },
      ),
      const SizedBox(height: AppSpacing.md),
      FutureBuilder<List<BillSummary>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const AppLoading();
          }
          if (snapshot.hasError) {
            return const AppErrorState(message: 'Sales load nahi huin.');
          }
          final rows = snapshot.data ?? [];
          if (rows.isEmpty) {
            return const AppEmptyState(message: 'Koi sale nahi mili.');
          }
          return Column(
            children: [
              for (final b in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.pop(context, b),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  LucideIcons.receiptText,
                                  color: Theme.of(context).colorScheme.primary,
                                  size: 20,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    b.number,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                BillStatusChip(bill: b),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              b.customer.isEmpty ? 'Cash customer' : b.customer,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            if (b.customerPhone.isNotEmpty)
                              Text(
                                b.customerPhone,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              billDateTime(b),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const Divider(height: 20),
                            AppAmountRow(
                              label: 'Sale total',
                              amount: b.total,
                              strong: true,
                            ),
                            if (b.due > 0)
                              AppAmountRow(
                                label: 'Baqi udhaar',
                                amount: b.due,
                                color: Theme.of(context).colorScheme.error,
                              ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(
                                  'Select Bill',
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Icon(
                                  LucideIcons.chevronRight,
                                  size: 18,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}
