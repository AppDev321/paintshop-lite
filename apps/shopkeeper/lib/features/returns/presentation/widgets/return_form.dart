import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../../billing/models/bill.dart';
import '../../../billing/models/lite_payment.dart';
import '../../models/return_record.dart';
import '../../models/return_quantity.dart';
import 'return_line_form.dart';

class ReturnForm extends StatefulWidget {
  const ReturnForm({
    super.key,
    required this.bill,
    required this.items,
    required this.maximumCredit,
    required this.maximumRefund,
  });
  final BillSummary bill;
  final List<ReturnableItem> items;
  final int maximumCredit, maximumRefund;
  @override
  State<ReturnForm> createState() => _ReturnFormState();
}

class _ReturnFormState extends State<ReturnForm> {
  final _lines = <ReturnLine>[];
  final _reason = TextEditingController(),
      _credit = TextEditingController(text: '0'),
      _cash = TextEditingController(text: '0'),
      _online = TextEditingController(text: '0');
  int get _total => _lines.fold<int>(0, (sum, line) => sum + line.amount);
  int? _money(String text) {
    try {
      return Money.parse(text.trim().isEmpty ? '0' : text);
    } on FormatException {
      return null;
    }
  }

  void _suggest() {
    final credit = _total < widget.maximumCredit
        ? _total
        : widget.maximumCredit;
    _credit.text = Money.format(credit);
    _cash.text = Money.format(
      (_total - credit).clamp(0, widget.maximumRefund).toInt(),
    );
    _online.text = '0';
  }

  @override
  void dispose() {
    for (final c in [_reason, _credit, _cash, _online]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _add(ReturnableItem item, {ReturnLine? existing}) async {
    final result = await showAppBottomSheet<ReturnLine>(
      context,
      title: 'Wapsi ka maal',
      builder: (_) =>
          ReturnLineForm(item: item, initialQuantity: existing?.quantity),
    );
    if (result != null && mounted) {
      setState(() {
        if (existing == null) {
          _lines.add(result);
        } else {
          final index = _lines.indexOf(existing);
          if (index >= 0) _lines[index] = result;
        }
        _suggest();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final credit = _money(_credit.text),
        cash = _money(_cash.text),
        online = _money(_online.text);
    final valid =
        _lines.isNotEmpty &&
        credit != null &&
        cash != null &&
        online != null &&
        credit <= widget.maximumCredit &&
        cash + online <= widget.maximumRefund &&
        credit + cash + online <= _total;
    final deduction = valid ? _total - credit - cash - online : 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.bill.number,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          widget.bill.customer.isEmpty ? 'Cash customer' : widget.bill.customer,
        ),
        const SizedBox(height: AppSpacing.md),
        for (final item in widget.items.where(
          (i) => !_lines.any((l) => l.itemId == i.id),
        ))
          Card(
            child: ListTile(
              title: Text(item.name),
              subtitle: Text(
                '${formatReturnQuantity(item.quantity)} ${item.unit} · Rs. ${Money.format(item.remainingAmount)}',
              ),
              trailing: const Icon(LucideIcons.plus),
              onTap: () => _add(item),
            ),
          ),
        if (widget.items.isEmpty)
          const AppEmptyState(message: 'Wapsi ke liye maal available nahi.'),
        for (final line in _lines)
          Card(
            child: ListTile(
              title: Text(line.name),
              subtitle: Text(
                '${formatReturnQuantity(line.quantity)} ${line.unit} · Rs. ${Money.format(line.amount)}',
              ),
              onTap: () => _add(
                widget.items.firstWhere((i) => i.id == line.itemId),
                existing: line,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Tadaad edit karein',
                    icon: const Icon(LucideIcons.pencil),
                    onPressed: () => _add(
                      widget.items.firstWhere((i) => i.id == line.itemId),
                      existing: line,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Maal hata dein',
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => setState(() {
                      _lines.remove(line);
                      _suggest();
                    }),
                  ),
                ],
              ),
            ),
          ),
        if (_lines.isNotEmpty) ...[
          AppAmountRow(label: 'Kul wapsi', amount: _total, strong: true),
          const SizedBox(height: AppSpacing.sm),
          if (widget.maximumCredit > 0) ...[
            Text(
              'Udhar adjustment limit: Rs. ${Money.format(widget.maximumCredit)}',
            ),
            AppTextField(
              label: 'Udhar adjust (Rs.)',
              controller: _credit,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Text(
            'Refund limit: Rs. ${Money.format((_total - (credit ?? 0)).clamp(0, widget.maximumRefund).toInt())}',
          ),
          AppTextField(
            label: 'Cash refund (Rs.)',
            controller: _cash,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            label: 'Online refund (Rs.)',
            controller: _online,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
          if (!valid)
            const Text(
              'Refund aur udhar adjustment kul wapsi aur available limits se zyada nahi ho sakte.',
            ),
          if (valid) ...[
            AppAmountRow(
              label: 'Actual refund',
              amount: cash + online,
              strong: true,
            ),
            if (deduction > 0) ...[
              AppAmountRow(label: 'Refund mein katoti', amount: deduction),
              const Text('Yeh farq customer ko baad mein dena nahi hoga.'),
            ],
          ],
          const SizedBox(height: AppSpacing.md),
          AppTextField(label: 'Wajah (optional)', controller: _reason),
        ],
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Wapsi Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: valid
              ? () async {
                  if (deduction > 0) {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: const Text('Kam refund confirm karein'),
                        content: Text(
                          'Rs. ${Money.format(deduction)} refund mein katoti hogi. Yeh final settlement hai, baqi payment nahi.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(dialogContext, false),
                            child: const Text('Wapas'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(dialogContext, true),
                            child: const Text('Confirm'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true || !context.mounted) return;
                  }
                  Navigator.pop(
                    context,
                    LiteReturnInput(
                      widget.bill.id,
                      {for (final line in _lines) line.itemId!: line.quantity},
                      credit,
                      [
                        if (cash > 0) LitePayment(PaymentMethod.cash, cash),
                        if (online > 0)
                          LitePayment(PaymentMethod.online, online),
                      ],
                      _reason.text.trim(),
                    ),
                  );
                }
              : null,
        ),
      ],
    );
  }
}
