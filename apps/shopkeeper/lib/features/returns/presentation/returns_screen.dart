import '../models/return_quantity.dart';
import '../../../core/widgets/app_date_group.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/app_amount_row.dart';
import '../../billing/data/billing_repository.dart';
import '../../billing/models/bill.dart';
import '../../billing/presentation/screens/bill_details_screen.dart';
import '../data/returns_repository.dart';
import '../models/return_record.dart';
import 'widgets/return_bill_picker.dart';
import 'widgets/return_form.dart';
import 'widgets/refund_form.dart';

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
      .read(returnsRepositoryProvider)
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
        .read(returnsRepositoryProvider)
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
      : 'Maal wapsi save nahi hui.';
  Future<void> _next() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    final generation = _generation;
    try {
      final rows = await _future;
      final next = await ref
          .read(returnsRepositoryProvider)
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

  Future<void> _create(bool manual) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final billing = ref.read(billingRepositoryProvider);
      final repo = ref.read(returnsRepositoryProvider);
      BillSummary? bill;
      if (!manual) {
        bill = await showAppBottomSheet<BillSummary>(
          context,
          heightFactor: .90,
          title: 'Original Sale Select Karein',
          builder: (_) =>
              ReturnBillPicker(search: (v) => billing.recent(search: v)),
        );
        if (bill == null || !mounted) {
          return;
        }
      }
      final items = bill == null
          ? <ReturnableItem>[]
          : await repo.items(bill.id);
      final commissions = bill == null
          ? <ReturnCommission>[]
          : await repo.commissions(bill.id);
      final accounts = (await billing.options()).accounts;
      if (!mounted) {
        return;
      }
      final input = await showAppBottomSheet<ReturnInput>(
        context,
        heightFactor: .90,
        title: 'Maal Wapsi',
        builder: (_) => ReturnForm(
          bill: bill,
          items: items,
          accounts: accounts,
          commissions: commissions,
        ),
      );
      if (input == null || !mounted) {
        return;
      }
      await repo.save(input);
      if (mounted) {
        _reload();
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

  Future<void> _refund(ReturnRecord record) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final accounts =
          (await ref.read(billingRepositoryProvider).options()).accounts;
      if (!mounted) {
        return;
      }
      final input = await showAppBottomSheet<BillPaymentPart>(
        context,
        title: 'Pending Refund',
        builder: (_) =>
            RefundForm(accounts: accounts, maximum: record.pending),
      );
      if (input == null || !mounted) {
        return;
      }
      await ref
          .read(returnsRepositoryProvider)
          .refund(record.id, input.accountId, input.amount);
      if (mounted) {
        _reload();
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

  Future<void> _print(ReturnRecord record) async {
    try {
      final items = await ref
          .read(returnsRepositoryProvider)
          .receiptItems(record.id);
      final doc = pw.Document();
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a5,
          build: (_) => [
            pw.Text(
              'MAAL WAPSI RECEIPT',
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(record.date),
            pw.Text(
              'Wapsi Reference: ${record.displayReference}',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            if (record.number.isNotEmpty)
              pw.Text('Original bill: ${record.number}'),
            if (record.reason.isNotEmpty) ...[
              pw.SizedBox(height: 6),
              pw.Text(
                'Wapsi ki wajah:',
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              pw.Text(record.reason),
            ],
            pw.Divider(),
            for (final item in items)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 5),
                child: pw.Text(
                  '${item.name} - ${formatReturnQuantity(item.quantity)} ${item.unit} - Rs. ${Money.format(item.amount)}',
                ),
              ),
            pw.Divider(),
            pw.Text('Total: Rs. ${Money.format(record.total)}'),
            pw.Text('Adjusted: Rs. ${Money.format(record.offset)}'),
            pw.Text('Refund: Rs. ${Money.format(record.refund)}'),
            pw.Text('Pending: Rs. ${Money.format(record.pending)}'),
          ],
        ),
      );
      await Printing.layoutPdf(
        name: 'Return-${record.id}.pdf',
        format: PdfPageFormat.a5,
        onLayout: (_) => doc.save(),
      );
    } catch (e) {
      if (mounted) {
        showAppMessage(context, 'Receipt print nahi hui.', isError: true);
      }
    }
  }

  Future<void> _exchange(ReturnRecord record) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final billing = ref.read(billingRepositoryProvider);
      final bill = await showAppBottomSheet<BillSummary>(
        context,
        heightFactor: .90,
        title: 'Exchange Bill Select Karein',
        builder: (_) => ReturnBillPicker(
          search: (v) async =>
              (await billing.recent(search: v))
                  .where((b) => b.due > 0 && b.id != record.billId)
                  .toList(),
        ),
      );
      if (bill == null || !mounted) {
        return;
      }
      final amount = bill.due < record.pending ? bill.due : record.pending;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Exchange adjust karein?'),
          content: Text(
            '${bill.number} par Rs. ${Money.format(amount)} adjust honge.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Nahi'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Adjust'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) {
        return;
      }
      await ref
          .read(returnsRepositoryProvider)
          .exchange(record.id, bill.id, amount);
      if (mounted) {
        _reload();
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
            onPressed: _busy ? null : () => _create(false),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            label: 'Bina Sale Wapsi',
            style: AppButtonStyle.secondary,
            onPressed: _busy ? null : () => _create(true),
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
                    final r = rows[i],
                        color = r.pending > 0 ? colors.error : colors.primary;
                    return AppDateGroup(
                      date: r.date,
                      previous: i == 0 ? null : rows[i - 1].date,
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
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
                                      r.number.isEmpty
                                          ? 'Bina sale wapsi'
                                          : r.number,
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
                                      r.pending > 0 ? 'Pending' : 'Clear',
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
                              const Divider(height: 24),
                              AppAmountRow(
                                label: 'Kul wapsi',
                                amount: r.total,
                                strong: true,
                              ),
                              if (r.offset > 0)
                                AppAmountRow(
                                  label: 'Udhaar adjust',
                                  amount: r.offset,
                                ),
                              AppAmountRow(
                                label: 'Refund paid',
                                amount: r.refund,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: AppSpacing.xs,
                                ),
                                decoration: BoxDecoration(
                                  color: r.pending > 0
                                      ? colors.errorContainer
                                      : colors.primaryContainer,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: AppAmountRow(
                                  label: 'Baqi refund',
                                  amount: r.pending,
                                  strong: true,
                                  color: color,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              const Divider(height: 16),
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
                              if (r.pending > 0) ...[
                                AppButton(
                                  label: 'Refund Payment',
                                  icon: LucideIcons.wallet,
                                  onPressed: _busy ? null : () => _refund(r),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                AppButton(
                                  label: 'Exchange Adjust',
                                  style: AppButtonStyle.secondary,
                                  onPressed: _busy ? null : () => _exchange(r),
                                ),
                              ],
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
