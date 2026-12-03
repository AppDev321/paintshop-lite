import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/product_item.dart';

class ProductForm extends StatefulWidget {
  const ProductForm({super.key, this.product, this.initialName = ''});

  final String initialName;

  final ProductItem? product;

  @override
  State<ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<ProductForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.product?.name ?? widget.initialName,
  );
  late final _unit = TextEditingController(
    text: widget.product?.unit ?? 'Piece',
  );
  late final _rate = TextEditingController(
    text: widget.product?.rate == null
        ? ''
        : Money.format(widget.product!.rate!),
  );
  late final _brand = TextEditingController(text: widget.product?.brand);
  late final _category = TextEditingController(text: widget.product?.category);
  late final _size = TextEditingController(text: widget.product?.size);
  late final _color = TextEditingController(text: widget.product?.color);
  late final _grade = TextEditingController(text: widget.product?.grade);
  late bool _active = widget.product?.active ?? true;

  @override
  void dispose() {
    for (final controller in [
      _name,
      _unit,
      _rate,
      _brand,
      _category,
      _size,
      _color,
      _grade,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _required(String? value) =>
      (value ?? '').trim().isEmpty ? 'Yeh field zaroori hai.' : null;

  void _submit() {
    if (!_form.currentState!.validate()) {
      return;
    }
    Navigator.pop(
      context,
      ProductInput(
        name: _name.text,
        unit: _unit.text,
        rate: _rate.text.trim().isEmpty ? null : Money.parse(_rate.text),
        brand: _brand.text,
        category: _category.text,
        size: _size.text,
        color: _color.text,
        grade: _grade.text,
        active: _active,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Naam aur unit zaroori hain. Baqi details optional hain.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          prefixIcon: LucideIcons.package,
          label: 'Maal ka naam',
          controller: _name,
          validator: _required,
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(label: 'Unit', controller: _unit, validator: _required),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Rate (Rs.) — optional',
          controller: _rate,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (value) {
            if ((value ?? '').trim().isEmpty) {
              return null;
            }
            try {
              return Money.parse(value!) > 0 ? null : 'Rate zero se zyada ho.';
            } on FormatException {
              return 'Sahi rate likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(top: AppSpacing.md),
          title: const Text('Mazeed details (optional)'),
          children: [
            AppTextField(label: 'Brand', controller: _brand),
            const SizedBox(height: AppSpacing.md),
            AppTextField(label: 'Category', controller: _category),
            const SizedBox(height: AppSpacing.md),
            AppTextField(label: 'Size', controller: _size),
            const SizedBox(height: AppSpacing.md),
            AppTextField(label: 'Color', controller: _color),
            const SizedBox(height: AppSpacing.md),
            AppTextField(label: 'Quality', controller: _grade),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
        if (widget.product != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Maal active hai'),
            value: _active,
            onChanged: (value) => setState(() => _active = value),
          ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _submit,
        ),
      ],
    ),
  );
}
