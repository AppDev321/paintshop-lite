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
import '../../../core/widgets/app_financial_summary.dart';
import '../../billing/data/billing_repository.dart';
import '../../billing/models/bill.dart';
import '../../billing/presentation/screens/bill_details_screen.dart';
import '../../billing/presentation/widgets/bill_status_chip.dart';
import '../data/returns_repository.dart';
import '../models/return_record.dart';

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
              _ReturnBillPicker(search: (v) => billing.recent(search: v)),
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
        builder: (_) => _ReturnForm(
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
            _RefundForm(accounts: accounts, maximum: record.pending),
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
                  '${item.name} - ${_quantity(item.quantity)} ${item.unit} - Rs. ${Money.format(item.amount)}',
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
        builder: (_) => _ReturnBillPicker(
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

class _ReturnBillPicker extends StatefulWidget {
  const _ReturnBillPicker({required this.search});
  final Future<List<BillSummary>> Function(String) search;
  @override
  State<_ReturnBillPicker> createState() => _ReturnBillPickerState();
}

class _ReturnBillPickerState extends State<_ReturnBillPicker> {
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

class _ReturnForm extends StatefulWidget {
  const _ReturnForm({
    required this.bill,
    required this.items,
    required this.accounts,
    required this.commissions,
  });
  final List<ReturnCommission> commissions;
  final BillSummary? bill;
  final List<ReturnableItem> items;
  final List<BillAccount> accounts;
  @override
  State<_ReturnForm> createState() => _ReturnFormState();
}

class _ReturnFormState extends State<_ReturnForm> {
  final _lines = <ReturnLine>[];
  late final _commissionFields = {
    for (final c in widget.commissions) c.id: TextEditingController(),
  };
  final _reason = TextEditingController(),
      _offset = TextEditingController(),
      _refund = TextEditingController();
  late String? _account =
      widget.accounts.where((a) => a.defaultCash).firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;
  String? _error;
  bool _fullRefund = true;
  int get _total => _lines.fold<int>(0, (s, l) => s + l.amount);
  int? _money(String text) {
    try {
      return Money.parse(text.trim().isEmpty ? '0' : text);
    } on FormatException {
      return null;
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    _offset.dispose();
    _refund.dispose();
    for (final c in _commissionFields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _add([ReturnableItem? item]) async {
    final result = await showAppBottomSheet<ReturnLine>(
      context,
      heightFactor: .90,
      title: 'Wapsi ka maal',
      builder: (_) => _ReturnLineForm(item: item),
    );
    if (result != null && mounted) {
      setState(() {
        _lines.add(result);
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final offset = _money(_offset.text) ?? 0;
    final refund = _fullRefund
        ? (_total - offset).clamp(0, _total).toInt()
        : _money(_refund.text) ?? 0;
    final pending = _total - offset - refund;
    final registered = widget.bill?.customerPhone.isNotEmpty ?? false;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.bill != null)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(LucideIcons.receiptText, color: colors.primary),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          widget.bill!.number,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      BillStatusChip(bill: widget.bill!),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    widget.bill!.customer.isEmpty
                        ? 'Cash customer'
                        : widget.bill!.customer,
                    style: theme.textTheme.bodyMedium,
                  ),
                  AppAmountRow(
                    label: 'Original bill total',
                    amount: widget.bill!.total,
                  ),
                  AppAmountRow(
                    label: 'Is sale ka baqi',
                    amount: widget.bill!.due,
                    color: widget.bill!.due > 0 ? colors.error : colors.primary,
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        if (widget.bill != null) ...[
          Text('Available maal', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          for (final item in widget.items.where(
            (i) => !_lines.any((l) => l.itemId == i.id),
          ))
            Card(
              child: ListTile(
                leading: Icon(LucideIcons.package, color: colors.primary),
                title: Text(item.name),
                subtitle: Text(
                  'Available: ${_quantity(item.quantity)} ${item.unit} · Rs. ${Money.format(item.rate)} / ${item.unit}',
                ),
                trailing: Icon(LucideIcons.plus, color: colors.primary),
                onTap: () => _add(item),
              ),
            ),
          if (widget.items.isEmpty)
            const AppEmptyState(
              message: 'Is bill ka maal wapsi ke liye available nahi.',
            ),
        ] else
          AppButton(
            label: 'Maal Add Karein',
            icon: LucideIcons.plus,
            style: AppButtonStyle.secondary,
            onPressed: () => _add(),
          ),
        if (_lines.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text('Wapsi ka maal', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          for (final line in _lines)
            Card(
              child: ListTile(
                title: Text(line.name),
                subtitle: Text(
                  '${_quantity(line.quantity)} ${line.unit} · Rs. ${Money.format(line.amount)}',
                ),
                trailing: IconButton(
                  icon: Icon(LucideIcons.trash2, color: colors.error),
                  onPressed: () => setState(() => _lines.remove(line)),
                ),
              ),
            ),
        ],
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: widget.bill == null ? 'Wajah (zaroori)' : 'Wajah (optional)',
          controller: _reason,
        ),
        const SizedBox(height: AppSpacing.md),
        if (_lines.isNotEmpty) ...[
          Text('Refund aur adjustment', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.md),
          if (registered)
            AppTextField(
              label: 'Udhaar adjust (Rs.)',
              controller: _offset,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Baqi pura refund karein'),
              subtitle: const Text(
                'Off karein agar refund baad mein dena hai.',
              ),
              value: _fullRefund,
              onChanged: registered
                  ? (v) => setState(() => _fullRefund = v)
                  : null,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!_fullRefund)
            AppTextField(
              label: 'Abhi refund (Rs.)',
              controller: _refund,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
          if (refund > 0) ...[
            const SizedBox(height: AppSpacing.md),
            AppSelectionField(
              label: 'Refund account',
              value: _account,
              options: widget.accounts
                  .map((a) => AppSelectionOption(a.id, a.name))
                  .toList(),
              onChanged: (v) => setState(() => _account = v),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          AppFinancialSummary(
            title: 'Settlement Summary',
            balanceLabel: 'Pending refund',
            balance: pending,
            children: [
              AppAmountRow(label: 'Kul wapsi', amount: _total, strong: true),
              AppAmountRow(label: 'Udhaar adjust', amount: offset),
              AppAmountRow(label: 'Refund', amount: refund),
            ],
          ),
        ],
        if (_lines.isNotEmpty && widget.commissions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Painter commission adjustment',
            style: theme.textTheme.titleMedium,
          ),
          for (final c in widget.commissions) ...[
            AppAmountRow(label: c.name, amount: c.available),
            AppTextField(
              label: 'Commission kam karein (optional)',
              controller: _commissionFields[c.id],
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(_error!, style: TextStyle(color: colors.error)),
          ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Wapsi Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _lines.isEmpty
              ? null
              : () {
                  if (_lines.isEmpty ||
                      (!registered && pending != 0) ||
                      pending < 0 ||
                      _money(_offset.text) == null ||
                      (!_fullRefund && _money(_refund.text) == null) ||
                      (refund > 0 && _account == null) ||
                      (widget.bill == null && _reason.text.trim().isEmpty)) {
                    setState(
                      () => _error =
                          'Maal, wajah aur settlement ki raqam check karein.',
                    );
                    return;
                  }
                  final adjustments = <String, int>{};
                  for (final c in widget.commissions) {
                    final amount = _money(_commissionFields[c.id]!.text);
                    if (amount == null || amount > c.available) {
                      setState(
                        () => _error = 'Commission adjustment check karein.',
                      );
                      return;
                    }
                    if (amount > 0) {
                      adjustments[c.id] = amount;
                    }
                  }
                  Navigator.pop(
                    context,
                    ReturnInput(
                      widget.bill?.id,
                      List.of(_lines),
                      _reason.text,
                      offset,
                      refund,
                      _account,
                      commissions: adjustments,
                    ),
                  );
                },
        ),
      ],
    );
  }
}

String _quantity(int value) {
  if (value % 1000 == 0) {
    return '${value ~/ 1000}';
  }
  return '${value ~/ 1000}.${(value % 1000).toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '')}';
}

class _ReturnLineForm extends StatefulWidget {
  const _ReturnLineForm({this.item});
  final ReturnableItem? item;
  @override
  State<_ReturnLineForm> createState() => _ReturnLineFormState();
}

class _ReturnLineFormState extends State<_ReturnLineForm> {
  final _name = TextEditingController(),
      _unit = TextEditingController(text: 'Piece'),
      _qty = TextEditingController(text: '1');
  late final _amount = TextEditingController(
    text: widget.item == null
        ? ''
        : Money.format(
            widget.item!.rate < widget.item!.remainingAmount
                ? widget.item!.rate
                : widget.item!.remainingAmount,
          ),
  );
  final _key = GlobalKey<FormState>();
  bool _partial = false;
  @override
  void dispose() {
    for (final c in [_name, _unit, _qty, _amount]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _key,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.item != null)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        LucideIcons.package,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          widget.item!.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Available: ${_quantity(widget.item!.quantity)} ${widget.item!.unit}',
                  ),
                  AppAmountRow(
                    label: 'Original rate',
                    amount: widget.item!.rate,
                  ),
                ],
              ),
            ),
          )
        else ...[
          AppTextField(
            label: 'Maal ka naam',
            controller: _name,
            validator: (v) => (v ?? '').trim().isEmpty ? 'Naam likhein.' : null,
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: 'Unit',
            controller: _unit,
            validator: (v) => (v ?? '').trim().isEmpty ? 'Unit likhein.' : null,
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Quantity',
          controller: _qty,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (v) {
            if (widget.item != null) {
              try {
                final q = BillLine.parseQuantity(v);
                final value =
                    (BigInt.from(q) * BigInt.from(widget.item!.rate) +
                        BigInt.from(500)) ~/
                    BigInt.from(1000);
                _amount.text = Money.format(
                  value > BigInt.from(widget.item!.remainingAmount)
                      ? widget.item!.remainingAmount
                      : value.toInt(),
                );
              } on FormatException {
                /* Keep existing amount while typing. */
              }
            }
          },
          validator: (v) {
            try {
              final q = BillLine.parseQuantity(v ?? '');
              return widget.item != null && q > widget.item!.quantity
                  ? 'Available quantity se zyada hai.'
                  : null;
            } on FormatException {
              return 'Sahi quantity likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Agreed refund (Rs.)',
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            try {
              final a = Money.parse(v ?? '');
              return widget.item != null && a > widget.item!.remainingAmount
                  ? 'Refund zyada hai.'
                  : null;
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Partial / damaged packing'),
            subtitle: const Text('Khula ya damaged maal ho to select karein.'),
            value: _partial,
            onChanged: (v) => setState(() => _partial = v),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Add Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: () {
            if (_key.currentState!.validate()) {
              Navigator.pop(
                context,
                ReturnLine(
                  widget.item?.id,
                  widget.item?.name ?? _name.text,
                  widget.item?.unit ?? _unit.text,
                  BillLine.parseQuantity(_qty.text),
                  Money.parse(_amount.text),
                  partial: _partial,
                ),
              );
            }
          },
        ),
      ],
    ),
  );
}

class _RefundForm extends StatefulWidget {
  const _RefundForm({required this.accounts, required this.maximum});
  final List<BillAccount> accounts;
  final int maximum;
  @override
  State<_RefundForm> createState() => _RefundFormState();
}

class _RefundFormState extends State<_RefundForm> {
  late final _amount = TextEditingController(
    text: Money.format(widget.maximum),
  );
  late String? _account =
      widget.accounts.where((a) => a.defaultCash).firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;
  final _key = GlobalKey<FormState>();
  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _key,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppAmountRow(
          label: 'Baqi refund',
          amount: widget.maximum,
          strong: true,
        ),
        AppTextField(
          label: 'Refund raqam',
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            try {
              final n = Money.parse(v ?? '');
              return n <= 0 || n > widget.maximum
                  ? 'Sahi raqam likhein.'
                  : null;
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppSelectionField(
          label: 'Account',
          value: _account,
          options: widget.accounts
              .map((a) => AppSelectionOption(a.id, a.name))
              .toList(),
          onChanged: (v) => setState(() => _account = v),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Refund Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _account == null
              ? null
              : () {
                  if (_key.currentState!.validate()) {
                    Navigator.pop(
                      context,
                      BillPaymentPart(_account!, Money.parse(_amount.text)),
                    );
                  }
                },
        ),
      ],
    ),
  );
}
