import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import 'payment_checkout_summary.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../khata/models/khata.dart';
import '../../../khata/presentation/widgets/khata_person_form.dart';
import '../../models/bill.dart';
import '../../models/lite_payment.dart';
import '../../use_cases/allocate_payment.dart';
import 'customer_picker.dart';
import 'painter_commission_form.dart';

class LiteBillPaymentForm extends StatefulWidget {
  const LiteBillPaymentForm({
    super.key,
    required this.subtotal,
    required this.searchCustomers,
    required this.searchPainters,
    required this.createCustomer,
    required this.createPainter,
  });
  final int subtotal;
  final Future<List<KhataPerson>> Function(String) searchCustomers;
  final Future<List<BillPainter>> Function(String) searchPainters;
  final Future<KhataPerson> Function(String, String) createCustomer;
  final Future<String> Function(String, String) createPainter;

  @override
  State<LiteBillPaymentForm> createState() => _LiteBillPaymentFormState();
}

class _LiteBillPaymentFormState extends State<LiteBillPaymentForm> {
  final _discount = TextEditingController(text: '0');
  late final _cash = TextEditingController(text: Money.format(widget.subtotal));
  final _online = TextEditingController(text: '0');
  KhataPerson? _customer;
  final _commissions = <String, PainterCommissionInput>{};
  bool _percent = false;
  bool _showDiscount = false;
  PaymentMethod? _fullMethod = PaymentMethod.cash;
  bool _busy = false;

  @override
  void dispose() {
    _discount.dispose();
    _cash.dispose();
    _online.dispose();
    super.dispose();
  }

  int _amount(String value) => Money.parse(value.trim().isEmpty ? '0' : value);
  int get _discountAmount {
    final value = _amount(_discount.text);
    if (_percent) {
      if (value > 10000) {
        throw const FormatException('Discount 100% se zyada nahi.');
      }
      return (BigInt.from(widget.subtotal) *
              BigInt.from(value) ~/
              BigInt.from(10000))
          .toInt();
    }
    if (value > widget.subtotal) {
      throw const FormatException('Discount sale se zyada nahi.');
    }
    return value;
  }

  List<LitePayment> get _receipts => [
    if (_amount(_cash.text) > 0)
      LitePayment(PaymentMethod.cash, _amount(_cash.text)),
    if (_amount(_online.text) > 0)
      LitePayment(PaymentMethod.online, _amount(_online.text)),
  ];

  LitePaymentAllocation _allocation() => allocatePayment(
    total: widget.subtotal - _discountAmount,
    previousDue: _customer?.balance ?? 0,
    registeredCustomer: _customer != null,
    receipts: _receipts,
  );

  void _error(Object e) {
    if (mounted) {
      showAppMessage(
        context,
        e is FormatException
            ? e.message
            : e is StateError
            ? e.message.toString()
            : 'Record save nahi hua.',
        isError: true,
      );
    }
  }

  Future<void> _selectCustomer() async {
    final person = await showAppBottomSheet<KhataPerson>(
      context,
      title: 'Customer Select Karein',
      builder: (_) => CustomerPicker(search: widget.searchCustomers),
    );
    if (person != null && mounted) setState(() => _customer = person);
  }

  Future<void> _newCustomer() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final input = await showAppBottomSheet<List<String>>(
        context,
        title: 'Naya Customer',
        builder: (_) => const KhataPersonForm(painter: false),
      );
      if (input == null || !mounted) return;
      final person = await widget.createCustomer(input[0], input[1]);
      if (mounted) setState(() => _customer = person);
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addPainter() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final total = widget.subtotal - _discountAmount;
      final entry = await showAppBottomSheet<PainterCommissionInput>(
        context,
        title: 'Painter Commission',
        builder: (_) => PainterCommissionForm(
          search: widget.searchPainters,
          total: total,
          excludedIds: _commissions.keys.toSet(),
        ),
      );
      if (entry == null || !mounted) return;
      if (entry.amount <= 0) {
        throw const FormatException('Commission zero se zyada honi chahiye.');
      }
      final id =
          entry.painterId ??
          await widget.createPainter(entry.name, entry.phone);
      if (mounted) setState(() => _commissions[id] = entry);
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyFullPayment() {
    final method = _fullMethod;
    if (method == null) return;
    final total = widget.subtotal - _discountAmount;
    _cash.text = method == PaymentMethod.cash ? Money.format(total) : '0';
    _online.text = method == PaymentMethod.online ? Money.format(total) : '0';
  }

  void _fullPayment(PaymentMethod method) {
    try {
      final total = widget.subtotal - _discountAmount;
      setState(() {
        _fullMethod = method;
        _cash.text = method == PaymentMethod.cash ? Money.format(total) : '0';
        _online.text = method == PaymentMethod.online ? Money.format(total) : '0';
      });
    } catch (e) {
      _error(e);
    }
  }

  void _discountChanged() {
    setState(() {
      try {
        _applyFullPayment();
      } on FormatException {
        // Keep entered receipts while the discount input is incomplete.
      }
    });
  }

  void _changeDiscountMode(bool percent) {
    if (_percent == percent) return;
    _percent = percent;
    _discount.text = '0';
    _discountChanged();
  }

  void _manualPayment(String _) => setState(() => _fullMethod = null);

  void _save() {
    if (_busy) return;
    try {
      _allocation();
      Navigator.pop(
        context,
        LiteBillPaymentInput(
          receipts: _receipts,
          discount: _discountAmount,
          customerId: _customer?.id,
          commissions: {
            for (final entry in _commissions.entries)
              entry.key: entry.value.amount,
          },
        ),
      );
    } catch (e) {
      _error(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    LitePaymentAllocation? allocation;
    int? total;
    String? error;
    try {
      total = widget.subtotal - _discountAmount;
      allocation = _allocation();
    } on FormatException catch (e) {
      error = e.message;
    }
    final theme = Theme.of(context);
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(AppDimensions.radius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Bill ki raqam', style: theme.textTheme.bodyMedium),
              Text(
                total == null ? '—' : 'Rs. ${Money.format(total)}',
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (total != null && total != widget.subtotal)
                Text('Kul sale Rs. ${Money.format(widget.subtotal)} · Discount Rs. ${Money.format(widget.subtotal - total)}'),
            ],
          ),
        ),
        TextButton.icon(
          onPressed: _busy ? null : () => setState(() => _showDiscount = !_showDiscount),
          icon: Icon(_showDiscount ? LucideIcons.chevronUp : LucideIcons.chevronDown),
          label: Text(_showDiscount ? 'Discount band karein' : 'Discount (optional)'),
        ),
        if (_showDiscount) ...[
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              ChoiceChip(label: const Text('Rs.'), selected: !_percent,
                onSelected: _busy ? null : (_) => _changeDiscountMode(false)),
              ChoiceChip(label: const Text('%'), selected: _percent,
                onSelected: _busy ? null : (_) => _changeDiscountMode(true)),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          AppTextField(
            label: _percent ? 'Discount (%)' : 'Discount (Rs.)',
            controller: _discount,
            enabled: !_busy,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => _discountChanged(),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        _customerSection(context),
        const SizedBox(height: AppSpacing.md),
        Text('Payment ka tareeqa', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            ChoiceChip(
              label: const Text('Pura Cash'),
              selected: _fullMethod == PaymentMethod.cash,
              onSelected: _busy ? null : (_) => _fullPayment(PaymentMethod.cash),
            ),
            ChoiceChip(
              label: const Text('Pura Online'),
              selected: _fullMethod == PaymentMethod.online,
              onSelected: _busy ? null : (_) => _fullPayment(PaymentMethod.online),
            ),
            ChoiceChip(
              label: const Text('Custom / Udhar'),
              selected: _fullMethod == null,
              onSelected: _busy ? null : (_) => setState(() => _fullMethod = null),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _paymentFields(),
        const SizedBox(height: AppSpacing.md),
        PaymentCheckoutSummary(allocation: allocation, error: error),
        const SizedBox(height: AppSpacing.sm),
        if (_commissions.isNotEmpty)
          for (final entry in _commissions.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(entry.value.name),
              subtitle: Text('Commission: Rs. ${Money.format(entry.value.amount)}'),
              trailing: IconButton(
                tooltip: 'Commission hata dein',
                icon: const Icon(LucideIcons.x),
                onPressed: _busy ? null : () => setState(() => _commissions.remove(entry.key)),
              ),
            ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _addPainter,
          icon: const Icon(LucideIcons.plus),
          label: const Text('Painter Commission (optional)'),
        ),
      ],
    );
    final save = AppButton(
      label: 'Sale Save Karein',
      icon: LucideIcons.check,
      fullWidth: true,
      onPressed: _busy || allocation == null ? null : _save,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxHeight < 180 || !constraints.hasBoundedHeight) {
          return SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [body, const SizedBox(height: AppSpacing.sm), save],
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                child: body,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            save,
          ],
        );
      },
    );
  }

  Widget _customerSection(BuildContext context) {
    final customer = _customer;
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(LucideIcons.userRound, color: AppColors.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(customer?.name ?? 'Cash customer', style: theme.textTheme.titleSmall),
                      Text(customer == null
                          ? 'Udhar ke liye customer zaroori hai'
                          : 'Purana udhar: Rs. ${Money.format(customer.balance)}',
                        style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                if (customer != null)
                  IconButton(
                    tooltip: 'Customer hata dein',
                    icon: const Icon(LucideIcons.x),
                    onPressed: _busy ? null : () => setState(() => _customer = null),
                  ),
              ],
            ),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                TextButton(onPressed: _busy ? null : _selectCustomer,
                  child: Text(customer == null ? 'Customer select' : 'Customer badlein')),
                TextButton(onPressed: _busy ? null : _newCustomer,
                  child: const Text('Naya customer')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _paymentFields() {
    final cash = AppTextField(
      label: 'Cash (Rs.)',
      controller: _cash,
      enabled: !_busy,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: _manualPayment,
    );
    final online = AppTextField(
      label: 'Online (Rs.)',
      controller: _online,
      enabled: !_busy,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: _manualPayment,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (constraints.maxWidth >= 300 * scale) {
          return Row(children: [
            Expanded(child: cash),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: online),
          ]);
        }
        return Column(children: [cash, const SizedBox(height: AppSpacing.sm), online]);
      },
    );
  }
}
