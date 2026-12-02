import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/bill.dart';
import '../../../khata/models/khata.dart';
import 'painter_commission_form.dart';

class BillPaymentForm extends StatefulWidget {
  const BillPaymentForm({
    super.key,
    required this.subtotal,
    required this.accounts,
    this.initial,
    required this.searchPainters,
    required this.searchCustomers,
  });

  final int subtotal;
  final List<BillAccount> accounts;
  final BillPaymentInput? initial;
  final Future<List<BillPainter>> Function(String) searchPainters;
  final Future<List<KhataPerson>> Function(String) searchCustomers;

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
    text: Money.format(widget.initial?.primaryAmount ?? widget.subtotal),
  );
  late String? _account =
      widget.initial?.accountId ??
      widget.accounts.where((a) => a.defaultCash).firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;
  late final _extra = <_PaymentField>[
    for (final p in widget.initial?.extraPayments ?? <BillPaymentPart>[])
      _PaymentField(p.accountId, Money.format(p.amount)),
  ];
  bool _editedAmount = false;
  late KhataPerson? _customer = widget.initial?.customerId == null
      ? null
      : KhataPerson(
          widget.initial!.customerId!,
          widget.initial!.customerName,
          widget.initial!.customerPhone,
          widget.initial!.previousDue,
          widget.initial!.advanceUsed,
        );
  late bool _useAdvance = (widget.initial?.advanceUsed ?? 0) > 0;
  int get _advance => !_useAdvance || _customer == null || _total <= 0
      ? 0
      : (_customer!.advance < _total ? _customer!.advance : _total);
  int get _maximum => _total - _advance + (_customer?.balance ?? 0);
  Future<void> _selectCustomer() async {
    final customer = await showAppBottomSheet<KhataPerson>(
      context,
      title: 'Customer Select Karein',
      builder: (_) => _CustomerPicker(search: widget.searchCustomers),
    );
    if (customer == null || !mounted) {
      return;
    }
    setState(() {
      _customer = customer;
      _name.text = customer.name;
      _phone.text = customer.phone;
      _showCustomer = true;
      _useAdvance = false;
      _validationError = null;
    });
  }

  String? _validationError;
  late final _commissions = <PainterCommissionInput>[
    ...?widget.initial?.commissions,
  ];

  Future<void> _addCommission() async {
    final result = await showAppBottomSheet<PainterCommissionInput>(
      context,
      title: 'Painter Commission',
      builder: (_) => PainterCommissionForm(
        search: widget.searchPainters,
        total: _total > 0 ? _total : 0,
        excludedIds: _commissions
            .map((p) => p.painterId)
            .whereType<String>()
            .toSet(),
      ),
    );
    if (result != null && mounted) {
      final duplicate = _commissions.any(
        (p) =>
            (result.painterId != null && p.painterId == result.painterId) ||
            (p.phone.trim().isNotEmpty &&
                p.phone.trim() == result.phone.trim()) ||
            (p.phone.trim().isEmpty &&
                result.phone.trim().isEmpty &&
                p.name.trim().toLowerCase() ==
                    result.name.trim().toLowerCase()),
      );
      if (duplicate) {
        setState(() => _validationError = 'Yeh painter pehle se add hai.');
      } else {
        setState(() {
          _commissions.add(result);
          _validationError = null;
        });
      }
    }
  }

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
  int? get _received {
    final primary = _money(_paid.text);
    if (primary == null) {
      return null;
    }
    var total = primary;
    for (final field in _extra) {
      final amount = _money(field.amount.text);
      if (amount == null) {
        return null;
      }
      total += amount;
    }
    return total;
  }

  bool get _canAddPayment =>
      _extra.length < 19 &&
      widget.accounts.any(
        (a) => a.id != _account && !_extra.any((p) => p.accountId == a.id),
      );

  void _addPayment() {
    final available = widget.accounts
        .where(
          (a) => a.id != _account && !_extra.any((p) => p.accountId == a.id),
        )
        .firstOrNull;
    if (available == null) {
      return;
    }
    setState(() {
      final remaining = _due > 0 ? _due : 0;
      _extra.add(
        _PaymentField(
          available.id,
          remaining == 0 ? '' : Money.format(remaining),
        ),
      );
      _editedAmount = true;
    });
  }

  void _removePayment(_PaymentField field) {
    setState(() => _extra.remove(field));
    // Dispose after the field is removed from the widget tree.
    WidgetsBinding.instance.addPostFrameCallback((_) => field.amount.dispose());
  }

  List<AppSelectionOption> _options(String? selected, {_PaymentField? field}) =>
      widget.accounts
          .where(
            (a) =>
                a.id == selected ||
                (a.id != _account &&
                    !_extra.any((p) => p != field && p.accountId == a.id)),
          )
          .map((a) => AppSelectionOption(a.id, a.name))
          .toList();

  int get _due => _total - _advance - (_received ?? 0);
  bool get _needsCustomer => _due > 0;

  @override
  void dispose() {
    for (final c in [_name, _phone, _discount, _paid]) {
      c.dispose();
    }
    for (final field in _extra) {
      field.amount.dispose();
    }
    super.dispose();
  }

  void _changeDiscount() {
    setState(() {
      if (!_editedAmount && _extra.isEmpty && widget.initial == null) {
        _paid.text = Money.format(_total > 0 ? _total : 0);
      }
    });
  }

  void _submit() {
    final valid = _form.currentState!.validate();
    if (!valid || _received == null || _received! > _maximum || _total <= 0) {
      setState(
        () => _validationError = _received != null && _received! > _maximum
            ? 'Bill Rs. ${Money.format(_total)} ka hai. Rs. ${Money.format(_received! - _total)} extra hain. Customer ka available udhaar check karein.'
            : 'Payment, discount aur customer ki maloomat check karein.',
      );
      return;
    }
    if ((_money(_paid.text) ?? 0) > 0 && _account == null) {
      setState(() => _validationError = 'Payment account select karein.');
      return;
    }
    Navigator.pop(
      context,
      BillPaymentInput(
        customerId: _customer?.id,
        previousDue: _customer?.balance ?? 0,
        advanceUsed: _advance,
        accountId: _account,
        paid: _received!,
        extraPayments: [
          for (final field in _extra)
            BillPaymentPart(field.accountId, _money(field.amount.text)!),
        ],
        commissions: List.of(_commissions),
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
            onChanged: (_) => setState(() {
              _editedAmount = true;
              _validationError = null;
            }),
            validator: (v) {
              final amount = _money(v ?? '');
              return amount == null ||
                      amount > _maximum ||
                      (v ?? '').trim().isEmpty
                  ? 'Sahi wasool raqam likhein.'
                  : null;
            },
          ),
          if ((_money(_paid.text) ?? 0) > 0 || _extra.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            AppSelectionField(
              label: 'Payment account',
              value: _account,
              options: _options(_account),
              onChanged: (v) => setState(() => _account = v),
            ),
          ],
          for (final field in _extra) ...[
            const SizedBox(height: AppSpacing.md),
            Card(
              key: ObjectKey(field),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: AppSelectionField(
                            label: 'Payment account',
                            value: field.accountId,
                            options: _options(field.accountId, field: field),
                            onChanged: (value) =>
                                setState(() => field.accountId = value),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Payment hatayein',
                          icon: const Icon(LucideIcons.trash2, size: 20),
                          onPressed: () => _removePayment(field),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      label: 'Wasool raqam',
                      controller: field.amount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() => _validationError = null),
                      validator: (value) {
                        final amount = _money(value ?? '');
                        return amount == null ||
                                amount <= 0 ||
                                amount > _maximum
                            ? 'Sahi raqam likhein.'
                            : null;
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_canAddPayment)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _addPayment,
                icon: const Icon(LucideIcons.plus),
                label: const Text('Payment Add Karein'),
              ),
            ),
          if (_extra.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                const Text('Total Wasool'),
                const Spacer(),
                Text(
                  'Rs. ${Money.format(_received ?? 0)}',
                  style: theme.textTheme.titleMedium,
                ),
              ],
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
          if (_needsCustomer ||
              _showCustomer ||
              _customer != null ||
              (_received ?? 0) > _total) ...[
            TextButton.icon(
              onPressed: _selectCustomer,
              icon: const Icon(LucideIcons.search),
              label: const Text('Existing customer select karein'),
            ),
            if (_customer != null) ...[
              Card(
                child: ListTile(
                  title: Text(
                    'Purana udhaar: Rs. ${Money.format(_customer!.balance)}',
                  ),
                  subtitle: Text(
                    'Advance: Rs. ${Money.format(_customer!.advance)}',
                  ),
                  trailing: IconButton(
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => setState(() {
                      _customer = null;
                      _useAdvance = false;
                    }),
                  ),
                ),
              ),
              if (_customer!.advance > 0)
                SwitchListTile(
                  title: const Text('Advance adjust karein'),
                  value: _useAdvance,
                  onChanged: (v) => setState(() {
                    _useAdvance = v;
                    if (!_editedAmount && _extra.isEmpty) {
                      _paid.text = Money.format(_total - _advance);
                    }
                  }),
                ),
              if ((_received ?? 0) > _total - _advance)
                Text(
                  'Purana udhaar wasooli: Rs. ${Money.format((_received ?? 0) - _total + _advance)}',
                ),
            ],
            const SizedBox(height: AppSpacing.md),
            Text(
              _needsCustomer ? 'Udhaar ke liye customer' : 'Customer',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              label: 'Naam',
              controller: _name,
              onChanged: (_) => setState(() {
                _customer = null;
                _useAdvance = false;
              }),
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
              onChanged: (_) => setState(() {
                _customer = null;
                _useAdvance = false;
              }),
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
          for (final commission in _commissions) ...[
            const SizedBox(height: AppSpacing.sm),
            Card(
              child: ListTile(
                leading: const Icon(LucideIcons.userRound),
                title: Text(commission.name),
                subtitle: Text(
                  'Commission: Rs. ${Money.format(commission.amount)}',
                ),
                trailing: IconButton(
                  icon: const Icon(LucideIcons.trash2),
                  onPressed: () =>
                      setState(() => _commissions.remove(commission)),
                ),
              ),
            ),
          ],
          if (_commissions.length < 20)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _addCommission,
                icon: const Icon(LucideIcons.plus),
                label: const Text('Painter Commission'),
              ),
            ),
          if (_validationError != null ||
              (_received != null && _received! > _maximum)) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    LucideIcons.circleAlert,
                    color: colors.onErrorContainer,
                    size: 20,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      _received != null && _received! > _maximum
                          ? 'Rs. ${Money.format(_received! - _total)} extra received. Wasool raqam kul hisaab se zyada hai.'
                          : _validationError!,
                      style: TextStyle(color: colors.onErrorContainer),
                    ),
                  ),
                ],
              ),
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

class _PaymentField {
  _PaymentField(this.accountId, String text)
    : amount = TextEditingController(text: text);

  String accountId;
  final TextEditingController amount;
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

class _CustomerPicker extends StatefulWidget {
  const _CustomerPicker({required this.search});
  final Future<List<KhataPerson>> Function(String) search;
  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  late Future<List<KhataPerson>> _future = widget.search('');
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppTextField(
        label: 'Naam ya mobile',
        prefixIcon: LucideIcons.search,
        onChanged: (v) {
          final result = widget.search(v);
          setState(() {
            _future = result;
          });
        },
      ),
      FutureBuilder<List<KhataPerson>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const AppLoading();
          }
          if (snapshot.hasError) {
            return const AppErrorState(message: 'Customer load nahi hua.');
          }
          final rows = snapshot.data ?? [];
          if (rows.isEmpty) {
            return const AppEmptyState(message: 'Customer nahi mila.');
          }
          return Column(
            children: [
              for (final p in rows)
                Card(
                  child: ListTile(
                    leading: const Icon(LucideIcons.userRound),
                    title: Text(p.name),
                    subtitle: Text(p.phone),
                    trailing: Text('Rs. ${Money.format(p.balance)}'),
                    onTap: () => Navigator.pop(context, p),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}
