import '../../../../core/widgets/app_date_group.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../billing/presentation/screens/bill_details_screen.dart';
import '../../models/khata.dart';
import '../khata_error.dart';

class KhataHistory extends StatefulWidget {
  const KhataHistory({
    super.key,
    required this.initial,
    required this.load,
    required this.onBillReturn,
  });
  final Future<void> Function() onBillReturn;
  final List<KhataEntry> initial;
  final Future<List<KhataEntry>> Function(int) load;
  @override
  State<KhataHistory> createState() => _HistoryState();
}

class _HistoryState extends State<KhataHistory> {
  late final _rows = [...widget.initial];
  late bool _more = _rows.length == 50;
  bool _busy = false;
  Future<void> _next() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final rows = await widget.load(_rows.length);
      if (mounted) {
        setState(() {
          _rows.addAll(rows);
          _more = rows.length == 50;
        });
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, khataErrorMessage(error), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => _rows.isEmpty
      ? const AppEmptyState(message: 'Abhi koi transaction nahi.')
      : ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          itemCount: _rows.length + (_more ? 1 : 0),
          itemBuilder: (context, i) {
            if (i == _rows.length) {
              return TextButton(
                onPressed: _busy ? null : _next,
                child: const Text('Aur dekhein'),
              );
            }
            final e = _rows[i];
            final date = DateTime.parse(e.date)
                .toUtc()
                .add(const Duration(hours: 5));
            final theme = Theme.of(context);
            final colors = theme.colorScheme;
            final paid = e.billPaid;
            final due = paid == null ? 0 : e.amount - paid;
            final statusColor = due <= 0
                ? colors.primary
                : (paid ?? 0) > 0
                ? AppColors.warningText
                : colors.error;
            final statusBackground = due <= 0
                ? colors.primaryContainer
                : (paid ?? 0) > 0
                ? AppColors.warningSurface
                : colors.errorContainer;
            return AppDateGroup(
              date: e.date,
              previous: i == 0 ? null : _rows[i - 1].date,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Card(
                  margin: EdgeInsets.zero,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: e.billId == null
                        ? null
                        : () async {
                            await openBillDetails(context, e.billId!);
                            if (mounted) {
                              await widget.onBillReturn();
                            }
                          },
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                paid != null
                                    ? LucideIcons.receiptText
                                    : LucideIcons.wallet,
                                size: 20,
                                color: colors.primary,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  e.label,
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                              if (paid != null) ...[
                                const SizedBox(width: AppSpacing.sm),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.sm,
                                    vertical: AppSpacing.xs,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusBackground,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    due <= 0
                                        ? 'Paid'
                                        : paid > 0
                                        ? 'Partial'
                                        : 'Udhaar',
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(color: statusColor),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            '${MaterialLocalizations.of(context).formatShortDate(date)} · ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
                            style: theme.textTheme.bodySmall,
                          ),
                          const Divider(height: 24),
                          AppAmountRow(
                            label: paid == null ? 'Raqam' : 'Sale total',
                            amount: e.amount,
                            strong: true,
                          ),
                          if (paid != null) ...[
                            AppAmountRow(label: 'Wasool', amount: paid),
                            const SizedBox(height: AppSpacing.sm),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                              ),
                              decoration: BoxDecoration(
                                color: due > 0
                                    ? colors.errorContainer
                                    : colors.primaryContainer,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: AppAmountRow(
                                label: 'Baqi udhaar',
                                amount: due,
                                color: due > 0 ? colors.error : colors.primary,
                                strong: true,
                              ),
                            ),
                          ],
                          if (e.billId != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(
                                  'Sale Details',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: colors.primary,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Icon(
                                  LucideIcons.chevronRight,
                                  size: 18,
                                  color: colors.primary,
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
}
