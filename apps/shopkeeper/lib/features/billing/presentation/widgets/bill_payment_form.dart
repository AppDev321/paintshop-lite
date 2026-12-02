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
  });
  final int subtotal;
  final List<BillAccount> accounts;

  @override
  State<BillPaymentForm> createState() => _BillPaymentFormState();
}

class _BillPaymentFormState extends State<BillPaymentForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _discount = TextEditingController(text: '0');
  late final _paid = TextEditingController(text: Money.format(widget.subtotal));
  late String? _account =
      widget.accounts.where((a) => a.defaultCash).firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;
  bool _custom = false;

  int _money(String text) {
    try {
      return Money.parse(text);
    } on FormatException {
      return 0;
    }
  }

  int get _total => widget.subtotal - _money(_discount.text);
  int get _received => _custom ? _money(_paid.text) : _total;
  @override
  void dispose() {
    for (final c in [_name, _phone, _discount, _paid]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) {
      return;
    }
    if (_received > 0 && _account == null) {
      showAppMessage(context, 'Payment account select karein.', isError: true);
      return;
    }
    Navigator.pop(
      context,
      BillPaymentInput(
        accountId: _account,
        paid: _received,
        discount: Money.parse(
          _discount.text.trim().isEmpty ? '0' : _discount.text,
        ),
        customerName: _name.text,
        customerPhone: _phone.text,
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
          'Total: Rs. ${Money.format(_total)}',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: AppSpacing.md),
        AppSelectionField(
          label: 'Payment account',
          value: _account,
          options: widget.accounts
              .map((a) => AppSelectionOption(a.id, a.name))
              .toList(),
          onChanged: (v) => setState(() => _account = v),
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Discount / Customer'),
          children: [
            AppTextField(
              label: 'Discount (Rs.)',
              controller: _discount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              validator: (v) {
                try {
                  return Money.parse((v ?? '').trim().isEmpty ? '0' : v!) <
                          widget.subtotal
                      ? null
                      : 'Discount total se kam ho.';
                } on FormatException {
                  return 'Sahi discount likhein.';
                }
              },
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Udhaar / Partial payment'),
          value: _custom,
          onChanged: (v) => setState(() {
            _custom = v;
            _paid.text = Money.format(v ? 0 : _total);
          }),
        ),
        if (_custom) ...[
          AppTextField(
            label: 'Wasool raqam',
            controller: _paid,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            validator: (v) {
              try {
                return Money.parse(v ?? '') <= _total
                    ? null
                    : 'Raqam total se zyada hai.';
              } on FormatException {
                return 'Sahi raqam likhein.';
              }
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          Text('Udhaar: Rs. ${Money.format(_total - _received)}'),
          const SizedBox(height: AppSpacing.md),
        ],
        AppTextField(
          label: 'Customer ka naam',
          controller: _name,
          validator: (v) => _received < _total && (v ?? '').trim().isEmpty
              ? 'Naam zaroori hai.'
              : null,
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Mobile (cash mein optional)',
          controller: _phone,
          keyboardType: TextInputType.phone,
          validator: (v) {
            final phone = (v ?? '').trim().replaceAll(RegExp(r'[\s-]'), '');
            if (phone.isEmpty && _received == _total) {
              return null;
            }
            return RegExp(r'^(03\d{9}|\+923\d{9})$').hasMatch(phone)
                ? null
                : 'Sahi mobile likhein.';
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Bill Save Karein',
          icon: Icons.check,
          fullWidth: true,
          onPressed: _submit,
        ),
      ],
    ),
  );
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
          icon: Icons.check,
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
