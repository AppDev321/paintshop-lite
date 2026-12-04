import '../../../core/widgets/app_date_group.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/finance_metrics.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../billing/models/bill.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../billing/presentation/screens/bill_details_screen.dart';
import '../controllers/returns_controller.dart';
import '../models/return_record.dart';
import 'widgets/return_bill_picker.dart';
import 'widgets/return_form.dart';

class ReturnsScreen extends ConsumerStatefulWidget {
  const ReturnsScreen({super.key, this.initialDates});
  final HistoryDates? initialDates;
  @override
  ConsumerState<ReturnsScreen> createState() => _ReturnsScreenState();
}

class _ReturnsScreenState extends ConsumerState<ReturnsScreen> {
  final _search = TextEditingController();
  late HistoryDates _dates = widget.initialDates ?? HistoryDates.period('Aaj');
  Timer? _debounce;
  int _generation = 0;
  late Future<List<ReturnRecord>> _future = ref
      .read(returnsControllerProvider)
      .list('', startDate: _dates.start, endDate: _dates.end);
  bool _busy = false;
  bool _more = true;
  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    _generation++;
    final future = ref
        .read(returnsControllerProvider)
        .list(
          _search.text.trim(),
          startDate: _dates.start,
          endDate: _dates.end,
        );
    setState(() {
      _future = future;
      _more = true;
    });
  }

  String _message(Object e) => e is StateError
      ? e.message.toString()
      : e is FormatException
      ? e.message
      : 'Maal wapsi save nahi hui (${e.runtimeType}).';
  Future<void> _next() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    final generation = _generation;
    try {
      final rows = await _future;
      if (!mounted || generation != _generation) return;
      final next = await ref
          .read(returnsControllerProvider)
          .list(
            _search.text.trim(),
            offset: rows.length,
            startDate: _dates.start,
            endDate: _dates.end,
          );
      if (mounted && generation == _generation) {
        setState(() {
          _future = Future.value([...rows, ...next]);
          _more = next.length == 40;
        });
      }
    } catch (e) {
      if (mounted) {
        showAppMessage(context, _message(e), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _create() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final controller = ref.read(returnsControllerProvider);
      final bill = await showAppBottomSheet<BillSummary>(
        context,
        heightFactor: .90,
        title: 'Original Sale Select Karein',
        builder: (_) => ReturnBillPicker(search: controller.searchBills),
      );
      if (bill == null || !mounted) return;
      final data = await controller.formData(bill.id);
      if (!mounted) return;
      final input = await showAppBottomSheet<LiteReturnInput>(
        context,
        heightFactor: .90,
        title: 'Maal Wapsi',
        builder: (_) => ReturnForm(
          bill: bill,
          items: data.items,
          maximumCredit: data.maximumCredit,
          maximumRefund: data.maximumRefund,
        ),
      );
      if (input == null || !mounted) return;
      await controller.save(input);
      if (mounted) {
        ref.invalidate(dashboardProvider);
        _reload();
      }
    } catch (e) {
      if (mounted) showAppMessage(context, _message(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _print(ReturnRecord record) async {
    try {
      await ref.read(returnsControllerProvider).printReceipt(record);
    } catch (e) {
      if (mounted) {
        showAppMessage(
          context,
          'Receipt print nahi hui (${e.runtimeType}).',
          isError: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(
            label: 'Sale se Maal Wapsi',
            icon: LucideIcons.undo2,
            onPressed: _busy ? null : _create,
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: 'Sale no, Wapsi ref no',
            controller: _search,
            prefixIcon: LucideIcons.search,
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 250), () {
                if (mounted) _reload();
              });
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          AppHistoryDates(
            value: _dates,
            onChanged: (value) {
              _dates = value;
              _reload();
            },
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: FutureBuilder<List<ReturnRecord>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const AppLoading();
                }
                if (snapshot.hasError) {
                  return AppErrorState(
                    message: 'Maal wapsi load nahi hui.',
                    onRetry: _reload,
                  );
                }
                final rows = snapshot.data ?? [];
                if (rows.isEmpty) {
                  return const AppEmptyState(
                    message: 'Abhi koi maal wapsi nahi.',
                  );
                }
                final more = _more && rows.length % 40 == 0;
                return ListView.separated(
                  itemCount: rows.length + (more ? 1 : 0),
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.md),
                  itemBuilder: (context, i) {
                    if (i == rows.length) {
                      return TextButton(
                        onPressed: _busy ? null : _next,
                        child: const Text('Aur dekhein'),
                      );
                    }
                    final r = rows[i], color = colors.primary;
                    return AppDateGroup(
                      date: r.date,
                      previous: i == 0 ? null : rows[i - 1].date,
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    LucideIcons.undo2,
                                    color: colors.primary,
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      r.number,
                                      style: theme.textTheme.titleMedium,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.sm,
                                      vertical: AppSpacing.xs,
                                    ),
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: .12),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      r.deduction > 0 ? 'Katoti' : 'Clear',
                                      style: TextStyle(color: color),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Row(
                                children: [
                                  Icon(
                                    LucideIcons.calendarDays,
                                    size: 15,
                                    color: colors.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Expanded(
                                    child: Text(
                                      MaterialLocalizations.of(context)
                                          .formatMediumDate(
                                            DateTime.parse(r.date),
                                          ),
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                'Wapsi No.  ${r.displayReference}',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (r.reason.isNotEmpty) ...[
                                const SizedBox(height: AppSpacing.sm),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  decoration: BoxDecoration(
                                    color: colors.secondaryContainer,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: colors.secondary.withValues(
                                        alpha: .25,
                                      ),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            LucideIcons.messageSquareText,
                                            size: 16,
                                            color: colors.onSecondaryContainer,
                                          ),
                                          const SizedBox(width: AppSpacing.xs),
                                          Text(
                                            'Wapsi ki wajah',
                                            style: theme.textTheme.labelMedium
                                                ?.copyWith(
                                                  color: colors
                                                      .onSecondaryContainer,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: AppSpacing.xs),
                                      Text(
                                        r.reason,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color:
                                                  colors.onSecondaryContainer,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: AppSpacing.md),
                              ReportMetrics(
                                items: [
                                  ReportMetric('Kul wapsi', r.total),
                                  ReportMetric(
                                    'Refund diya',
                                    r.refund,
                                    color: colors.error,
                                  ),
                                  if (r.offset > 0)
                                    ReportMetric('Udhaar adjust', r.offset),
                                  if (r.deduction > 0)
                                    ReportMetric('Refund mein katoti', r.deduction),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: AppSpacing.sm,
                                runSpacing: AppSpacing.xs,
                                children: [
                                  if (r.billId != null)
                                    TextButton.icon(
                                      onPressed: () async {
                                        await openBillDetails(
                                          context,
                                          r.billId!,
                                        );
                                        if (mounted) {
                                          _reload();
                                        }
                                      },
                                      icon: const Icon(
                                        LucideIcons.receiptText,
                                        size: 18,
                                      ),
                                      label: const Text('Original Sale'),
                                    ),
                                  TextButton.icon(
                                    onPressed: _busy ? null : () => _print(r),
                                    icon: const Icon(
                                      LucideIcons.printer,
                                      size: 18,
                                    ),
                                    label: const Text('Print Receipt'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
