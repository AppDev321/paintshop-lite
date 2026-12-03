import '../../models/return_quantity.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../billing/models/bill.dart';
import '../../../billing/presentation/widgets/bill_status_chip.dart';
import '../../models/return_record.dart';
import 'return_line_form.dart';

class ReturnForm extends StatefulWidget {
  const ReturnForm({
    super.key,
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
  State<ReturnForm> createState() => _ReturnFormState();
}

class _ReturnFormState extends State<ReturnForm> {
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
      builder: (_) => ReturnLineForm(item: item),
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
                  const SizedBox(height: AppSpacing.md),
                  ReportMetrics(
                    items: [
                      ReportMetric('Kul bill', widget.bill!.total),
                      ReportMetric(
                        'Baqi udhaar',
                        widget.bill!.due,
                        color: colors.error,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        if (widget.bill != null) ...[
          Text('Wapsi ke liye maal', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          for (final item in widget.items.where(
            (i) => !_lines.any((l) => l.itemId == i.id),
          ))
            Card(
              margin: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: ListTile(
                leading: Icon(LucideIcons.package, color: colors.primary),
                title: Text(item.name),
                subtitle: Text(
                  'Mojood: ${formatReturnQuantity(item.quantity)} ${item.unit} · Rs. ${Money.format(item.rate)} / ${item.unit}',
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
              margin: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: ListTile(
                title: Text(line.name),
                subtitle: Text(
                  '${formatReturnQuantity(line.quantity)} ${line.unit} · Rs. ${Money.format(line.amount)}',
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
              label: 'Refund kis account se dein?',
              value: _account,
              options: widget.accounts
                  .map((a) => AppSelectionOption(a.id, a.name))
                  .toList(),
              onChanged: (v) => setState(() => _account = v),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Wapsi ka hisaab', style: theme.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  ReportMetrics(
                    items: [
                      ReportMetric('Kul wapsi', _total),
                      ReportMetric('Udhaar adjust', offset),
                      ReportMetric('Refund diya', refund, color: colors.error),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ReportMetrics(
                    items: [
                      ReportMetric('Baqi refund', pending, color: colors.error),
                    ],
                  ),
                ],
              ),
            ),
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
