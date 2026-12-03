import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/finance_chip.dart';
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
  int get _oldDue => (_customer?.balance ?? 0).clamp(0, 99999999999).toInt();
  int get _maximum => _total - _advance + _oldDue;
  int get _salePaid => (_received ?? 0)
      .clamp(0, (_total - _advance).clamp(0, 99999999999))
      .toInt();
  int get _recovered =>
      ((_received ?? 0) - _salePaid).clamp(0, _oldDue).toInt();
  int get _newDue =>
      (_total - _advance - _salePaid).clamp(0, 99999999999).toInt();

  Widget _amountRow(
    String label,
    int amount, {
    bool strong = false,
    bool warning = false,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: strong ? theme.textTheme.titleMedium : null,
            ),
          ),
          Text(
            'Rs. ${Money.format(amount)}',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: warning
                  ? theme.colorScheme.error
                  : strong
                  ? theme.colorScheme.primary
                  : null,
            ),
          ),
        ],
      ),
    );
  }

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
      final remaining = _maximum - (_received ?? 0);
      _extra.add(
        _PaymentField(
          available.id,
          remaining <= 0 ? '' : Money.format(remaining),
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
        _paid.text = Money.format(_total > 0 ? _total - _advance : 0);
      }
    });
  }

  void _submit() {
    final valid = _form.currentState!.validate();
    if (!valid || _received == null || _received! > _maximum || _total <= 0) {
      setState(
        () => _validationError = _received != null && _received! > _maximum
            ? 'Bill Rs. ${Money.format(_total)} ka hai. Rs. ${Money.format(_received! - _maximum)} extra hain. Customer ka available udhaar check karein.'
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
        previousDue: _oldDue,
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
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: colors.primaryContainer,
                        child: Icon(
                          LucideIcons.userRound,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _customer?.name ?? 'Cash customer',
                              style: theme.textTheme.titleMedium,
                            ),
                            Text(
                              _customer?.phone ??
                                  'Customer select karein (optional)',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (_customer != null)
                        IconButton(
                          tooltip: 'Customer hatayein',
                          icon: const Icon(LucideIcons.x),
                          onPressed: () {
                            setState(() {
                              _customer = null;
                              _name.clear();
                              _phone.clear();
                              _useAdvance = false;
                              _showCustomer = false;
                              _validationError = null;
                              if (!_editedAmount && _extra.isEmpty) {
                                _paid.text = Money.format(_total);
                              }
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  OutlinedButton.icon(
                    onPressed: _selectCustomer,
                    icon: const Icon(LucideIcons.search),
                    label: Text(
                      _customer == null
                          ? 'Customer Select Karein'
                          : 'Customer Badlein',
                    ),
                  ),
                  if (_customer == null)
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => _showCustomer = !_showCustomer),
                      icon: const Icon(LucideIcons.userRoundPlus),
                      label: const Text('Naya Customer'),
                    ),
                  if (_customer == null &&
                      (_showCustomer || _needsCustomer)) ...[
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
                        final phone = (v ?? '').trim().replaceAll(
                          RegExp(r'[\s-]'),
                          '',
                        );
                        if (phone.isEmpty && !_needsCustomer) {
                          return null;
                        }
                        return RegExp(r'^(03\d{9}|\+923\d{9})$').hasMatch(phone)
                            ? null
                            : 'Sahi mobile likhein.';
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Sale ka hisaab', style: theme.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  _amountRow('Nayi sale', widget.subtotal),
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

                  if ((_money(_discount.text) ?? 0) > 0)
                    _amountRow('Discount', -(_money(_discount.text) ?? 0)),
                  if (_customer != null)
                    _amountRow('Purana udhaar', _oldDue, warning: _oldDue > 0),
                  if (_customer != null && _customer!.advance > 0) ...[
                    _amountRow('Available advance', _customer!.advance),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Advance adjust karein'),
                      value: _useAdvance,
                      onChanged: (v) => setState(() {
                        _useAdvance = v;
                        if (!_editedAmount && _extra.isEmpty) {
                          _paid.text = Money.format(_total - _advance);
                        }
                      }),
                    ),
                    if (_advance > 0) _amountRow('Advance adjust', -_advance),
                  ],
                  const Divider(),
                  _amountRow('Kul hisaab', _maximum, strong: true),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Payment accounts', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            label: 'Wasool raqam (Rs.)',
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

          const SizedBox(height: AppSpacing.md),
          Card(
            color: colors.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Payment summary', style: theme.textTheme.titleMedium),
                  _amountRow('Total wasool', _received ?? 0, strong: true),
                  _amountRow('Nayi sale ki payment', _salePaid),
                  if (_advance > 0) _amountRow('Advance adjustment', _advance),
                  if (_oldDue > 0)
                    _amountRow('Purana udhaar wasooli', _recovered),
                  const Divider(),
                  _amountRow('Is sale ka baqi', _newDue, warning: _newDue > 0),
                  if (_customer != null) ...[
                    _amountRow(
                      'Purana baqi',
                      _oldDue - _recovered,
                      warning: _oldDue > _recovered,
                    ),
                    _amountRow(
                      'Kul baqi udhaar',
                      _newDue + _oldDue - _recovered,
                      strong: true,
                      warning: _newDue + _oldDue - _recovered > 0,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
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
                          ? 'Rs. ${Money.format(_received! - _maximum)} extra received. Wasool raqam kul hisaab se zyada hai.'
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
            label: 'Sale Save Karein',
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

class DailyOpeningInput {
  const DailyOpeningInput(this.amounts, this.reason, this.versions);
  final Map<String, int> amounts, versions;
  final String reason;
}

class DailyOpeningForm extends StatefulWidget {
  const DailyOpeningForm({
    super.key,
    required this.accounts,
    this.workerBalance = 0,
  });
  final List<BillAccount> accounts;
  final int workerBalance;
  @override
  State<DailyOpeningForm> createState() => _DailyOpeningFormState();
}

class _DailyOpeningFormState extends State<DailyOpeningForm> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  late final _fields = {
    for (final a in widget.accounts)
      a.id: TextEditingController(text: Money.format(a.savedOpening ?? 0)),
  };
  int? _parse(String value) {
    try {
      return Money.parse(value);
    } on FormatException {
      return null;
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _row(String label, int amount, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: AppSpacing.sm),
        Text(
          'Rs. ${Money.format(amount)}',
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final edit = widget.accounts.any((a) => a.savedOpening != null);
    final previous = widget.accounts.fold<int>(
      widget.workerBalance,
      (s, a) => s + a.openingBalance,
    );
    final total = widget.accounts.fold<int>(
      widget.workerBalance,
      (s, a) => s + (_parse(_fields[a.id]!.text) ?? 0),
    );
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            edit
                ? 'Subah ki sahi raqam likhein'
                : 'Aaj shop mein kitni raqam mojood hai?',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            edit
                ? 'Aaj ki sales aur payments nahi badlein gi.'
                : 'Zero bhi theek hai. Asal raqam confirm karein.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            color: colors.primaryContainer,
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Pichli recorded raqam',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Rs. ${Money.format(previous)}',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const Divider(),
                  for (final a in widget.accounts)
                    _row(a.name, a.openingBalance),
                  _row('Worker ke paas', widget.workerBalance),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          for (final a in widget.accounts) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          a.name == 'Cash in Hand'
                              ? LucideIcons.wallet
                              : LucideIcons.creditCard,
                          color: colors.primary,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            a.name,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _row(
                      edit ? 'Pehle darj opening' : 'Pichla balance',
                      a.savedOpening ?? a.openingBalance,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      label: 'Subah ki asal raqam (Rs.)',
                      controller: _fields[a.id],
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (v) {
                        final n = _parse(v ?? '');
                        return n == null || n < 0 || n > 99999999999
                            ? 'Sahi raqam likhein.'
                            : null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    FinanceChip(
                      'Raqam ka farq',
                      amount:
                          (_parse(_fields[a.id]!.text) ?? 0) -
                          (a.savedOpening ?? a.openingBalance),
                      color:
                          (_parse(_fields[a.id]!.text) ?? 0) <
                              (a.savedOpening ?? a.openingBalance)
                          ? colors.error
                          : colors.primary,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          FinanceChip(
            'Worker ki raqam (nahi badlegi)',
            amount: widget.workerBalance,
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: 'Farq ki wajah (optional)',
            controller: _reason,
            maxLines: 2,
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Aaj ki kul opening', style: theme.textTheme.labelLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Rs. ${Money.format(total)}',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: edit ? 'Opening Update Karein' : 'Opening Save Karein',
            icon: LucideIcons.check,
            fullWidth: true,
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(
                context,
                DailyOpeningInput(
                  {
                    for (final e in _fields.entries)
                      e.key: _parse(e.value.text)!,
                  },
                  _reason.text.trim(),
                  {
                    for (final a in widget.accounts)
                      if (a.openingVersion != null) a.id: a.openingVersion!,
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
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
              const SizedBox(height: AppSpacing.md),
              for (final p in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.pop(context, p),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer,
                                  child: Icon(
                                    LucideIcons.userRound,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.name,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                      Text(
                                        p.phone,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(LucideIcons.chevronRight, size: 18),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Container(
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              decoration: BoxDecoration(
                                color: p.balance > 0
                                    ? Theme.of(context)
                                          .colorScheme
                                          .errorContainer
                                    : Theme.of(context)
                                          .colorScheme
                                          .primaryContainer,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          p.balance > 0
                                              ? 'Baqi udhaar'
                                              : 'Hisaab clear',
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelLarge,
                                        ),
                                        Text(
                                          '${p.pendingBills} pending sales',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    'Rs. ${Money.format(p.balance)}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(
                                          color: p.balance > 0
                                              ? Theme.of(context)
                                                    .colorScheme
                                                    .error
                                              : Theme.of(context)
                                                    .colorScheme
                                                    .primary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            if (p.advance > 0)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpacing.sm,
                                ),
                                child: Text(
                                  'Advance: Rs. ${Money.format(p.advance)}',
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                ),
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
