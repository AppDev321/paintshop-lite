import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/finance_metrics.dart';
import '../../../products/models/product_item.dart';
import '../../models/bill.dart';

class BillLineForm extends StatefulWidget {
  const BillLineForm({super.key, this.product, this.line});

  final ProductItem? product;
  final BillLine? line;

  @override
  State<BillLineForm> createState() => _BillLineFormState();
}

class _BillLineFormState extends State<BillLineForm> {
  final _form = GlobalKey<FormState>();
  ProductItem? get _product => widget.line?.product ?? widget.product;
  late final _name = TextEditingController(text: _product?.name);
  late final _unit = TextEditingController(text: _product?.unit ?? 'Piece');
  late final _qty = TextEditingController(
    text: widget.line?.quantityText ?? '1',
  );
  late final _rate = TextEditingController(
    text: (widget.line?.rate ?? _product?.rate) == null
        ? ''
        : Money.format((widget.line?.rate ?? _product?.rate)!),
  );

  @override
  void dispose() {
    for (final c in [_name, _unit, _qty, _rate]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? value) =>
      (value ?? '').trim().isEmpty ? 'Zaroori field' : null;

  void _submit() {
    if (!_form.currentState!.validate()) {
      return;
    }
    final product =
        _product ??
        ProductItem(
          id: '',
          name: _name.text.trim(),
          unit: _unit.text.trim(),
          rate: null,
          active: true,
        );
    Navigator.pop(
      context,
      BillLine(
        product: product,
        quantity: BillLine.parseQuantity(_qty.text),
        rate: Money.parse(_rate.text),
      ),
    );
  }

  int get _previewTotal {
    try {
      return (BillLine.parseQuantity(_qty.text) * Money.parse(_rate.text) +
              500) ~/
          1000;
    } on FormatException {
      return 0;
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_product == null) ...[
          AppTextField(
            label: 'Maal ka naam',
            controller: _name,
            validator: _required,
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(label: 'Unit', controller: _unit, validator: _required),
          const SizedBox(height: AppSpacing.md),
        ] else
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _product!.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    _product!.details,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Quantity (tadaad)',
          onChanged: (_) => setState(() {}),
          controller: _qty,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            try {
              BillLine.parseQuantity(v ?? '');
              return null;
            } on FormatException {
              return 'Sahi quantity likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Rate (Rs.)',
          onChanged: (_) => setState(() {}),
          controller: _rate,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            try {
              return Money.parse(v ?? '') > 0 ? null : 'Rate zero se zyada ho.';
            } on FormatException {
              return 'Sahi rate likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        ReportMetrics(
          items: [
            ReportMetric(
              'Kul raqam',
              _previewTotal,
              color: Theme.of(context).colorScheme.primary,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: widget.line == null
              ? 'Sale mein add karein'
              : 'Maal update karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _submit,
        ),
      ],
    ),
  );
}
