import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/bill.dart';

class BillPaymentForm extends StatefulWidget {
  const BillPaymentForm({
    super.key,
    required this.subtotal,
    required this.accounts,
    this.initial,
  });

  final int subtotal;
  final List<BillAccount> accounts;
  final BillPaymentInput? initial;

  @override
  State<BillPaymentForm> createState() => _BillPaymentFormState();
}

class _BillPaymentFormState extends State<BillPaymentForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial?.customerName);
  late final _phone = TextEditingController(
    text: widget.initial?.customerPhone,
  );
  late final _discount = TextEditingController(
    text: widget.initial == null || widget.initial!.discount == 0
        ? ''
        : Money.format(widget.initial!.discount),
  );
  late final _paid = TextEditingController(
    text: Money.format(widget.initial?.paid ?? widget.subtotal),
  );
  late String? _account =
      widget.initial?.accountId ??
      widget.accounts.where((a) => a.defaultCash).firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;
  late bool _showCustomer = _name.text.isNotEmpty || _phone.text.isNotEmpty;
  late bool _showDiscount = _discount.text.isNotEmpty;

  int? _money(String text) {
    try {
      return Money.parse(text.trim().isEmpty ? '0' : text);
    } on FormatException {
      return null;
    }
  }

  int get _total => widget.subtotal - (_money(_discount.text) ?? 0);
  int? get _received => _money(_paid.text);
  int get _due => _total - (_received ?? 0);
  bool get _needsCustomer => _due > 0;

  @override
  void dispose() {
    for (final c in [_name, _phone, _discount, _paid]) {
      c.dispose();
    }
    super.dispose();
  }

  void _changeDiscount() {
    setState(() {
      _paid.text = Money.format(_total > 0 ? _total : 0);
    });
  }

  void _submit() {
    if (!_form.currentState!.validate()) {
      return;
    }
    if ((_received ?? 0) > 0 && _account == null) {
      showAppMessage(context, 'Payment account select karein.', isError: true);
      return;
    }
    Navigator.pop(
      context,
      BillPaymentInput(
        accountId: _account,
        paid: _received!,
        discount: _money(_discount.text)!,
        customerName: _name.text,
        customerPhone: _phone.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            color: colors.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Kul raqam', style: theme.textTheme.bodyMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Rs. ${Money.format(_total)}',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppTextField(
            label: 'Wasool raqam',
            controller: _paid,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            validator: (v) {
              final amount = _money(v ?? '');
              return amount == null ||
                      amount > _total ||
                      (v ?? '').trim().isEmpty
                  ? 'Sahi wasool raqam likhein.'
                  : null;
            },
          ),
          if ((_received ?? 0) > 0) ...[
            const SizedBox(height: AppSpacing.md),
            AppSelectionField(
              label: 'Payment account',
              value: _account,
              options: widget.accounts
                  .map((a) => AppSelectionOption(a.id, a.name))
                  .toList(),
              onChanged: (v) => setState(() => _account = v),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Text('Baqi udhaar', style: theme.textTheme.titleSmall),
              const Spacer(),
              Text(
                'Rs. ${Money.format(_due > 0 ? _due : 0)}',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: _due > 0 ? colors.error : colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (!_showDiscount)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _showDiscount = true),
                icon: const Icon(LucideIcons.plus),
                label: const Text('Discount'),
              ),
            ),
          if (_showDiscount) ...[
            const SizedBox(height: AppSpacing.sm),
            AppTextField(
              label: 'Discount (Rs.)',
              controller: _discount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => _changeDiscount(),
              validator: (v) {
                final amount = _money(v ?? '');
                return amount == null || amount >= widget.subtotal
                    ? 'Discount total se kam ho.'
                    : null;
              },
            ),
          ],
          if (!_needsCustomer && !_showCustomer)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _showCustomer = true),
                icon: const Icon(LucideIcons.userRoundPlus),
                label: const Text('Customer (optional)'),
              ),
            ),
          if (_needsCustomer || _showCustomer) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              _needsCustomer ? 'Udhaar ke liye customer' : 'Customer',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              label: 'Naam',
              controller: _name,
              validator: (v) =>
                  (_needsCustomer || _phone.text.trim().isNotEmpty) &&
                      (v ?? '').trim().isEmpty
                  ? 'Naam zaroori hai.'
                  : null,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              label: 'Mobile',
              controller: _phone,
              keyboardType: TextInputType.phone,
              validator: (v) {
                final phone = (v ?? '').trim().replaceAll(RegExp(r'[\s-]'), '');
                if (phone.isEmpty && !_needsCustomer) {
                  return null;
                }
                return RegExp(r'^(03\d{9}|\+923\d{9})$').hasMatch(phone)
                    ? null
                    : 'Sahi mobile likhein.';
              },
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: 'Bill Save Karein',
            icon: LucideIcons.check,
            fullWidth: true,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}

class DailyOpeningForm extends StatefulWidget {
  const DailyOpeningForm({super.key, required this.accounts});
  final List<BillAccount> accounts;
  @override
  State<DailyOpeningForm> createState() => _DailyOpeningFormState();
}

class _DailyOpeningFormState extends State<DailyOpeningForm> {
  final _form = GlobalKey<FormState>();
  late final _fields = {
    for (final a in widget.accounts) a.id: TextEditingController(text: '0'),
  };
  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final account in widget.accounts) ...[
          AppTextField(
            label: account.name,
            controller: _fields[account.id],
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (v) {
              try {
                Money.parse(v ?? '');
                return null;
              } on FormatException {
                return 'Sahi balance likhein.';
              }
            },
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        AppButton(
          label: 'Opening Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.pop(context, {
                for (final e in _fields.entries)
                  e.key: Money.parse(e.value.text),
              });
            }
          },
        ),
      ],
    ),
  );
}
