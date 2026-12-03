import '../../models/return_quantity.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/models/bill.dart';
import '../../models/return_record.dart';

class ReturnLineForm extends StatefulWidget {
  const ReturnLineForm({super.key, this.item});
  final ReturnableItem? item;
  @override
  State<ReturnLineForm> createState() => _ReturnLineFormState();
}

class _ReturnLineFormState extends State<ReturnLineForm> {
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
                    'Available: ${formatReturnQuantity(widget.item!.quantity)} ${widget.item!.unit}',
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ReportMetrics(
                    items: [ReportMetric('Asal rate', widget.item!.rate)],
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
          label: 'Wapsi ki tadaad',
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
          label: 'Wapsi ki raqam (Rs.)',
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
