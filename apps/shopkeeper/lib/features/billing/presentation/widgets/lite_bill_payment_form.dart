import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/app_amount_row.dart';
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

  void _fullCash() {
    try {
      final total = widget.subtotal - _discountAmount;
      setState(() {
        _cash.text = Money.format(total);
        _online.text = '0';
      });
    } catch (e) {
      _error(e);
    }
  }

  void _save() {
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
    try {
      total = widget.subtotal - _discountAmount;
      allocation = _allocation();
    } catch (_) {}
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppAmountRow(label: 'Kul sale', amount: widget.subtotal, strong: true),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            ChoiceChip(
              label: const Text('Discount Rs.'),
              selected: !_percent,
              onSelected: (_) => setState(() {
                _percent = false;
                _discount.text = '0';
              }),
            ),
            ChoiceChip(
              label: const Text('Discount %'),
              selected: _percent,
              onSelected: (_) => setState(() {
                _percent = true;
                _discount.text = '0';
              }),
            ),
          ],
        ),
        AppTextField(
          label: _percent ? 'Discount (%)' : 'Discount (Rs.)',
          controller: _discount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        if (total != null)
          AppAmountRow(label: 'Discount ke baad', amount: total, strong: true),
        const SizedBox(height: AppSpacing.md),
        if (_customer != null)
          Card(
            child: ListTile(
              title: Text(_customer!.name),
              subtitle: Text(
                'Purana udhar: Rs. ${Money.format(_customer!.balance)}',
              ),
              trailing: IconButton(
                icon: const Icon(LucideIcons.x),
                onPressed: () => setState(() => _customer = null),
              ),
            ),
          )
        else
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              OutlinedButton(
                onPressed: _busy ? null : _selectCustomer,
                child: const Text('Customer Select'),
              ),
              TextButton(
                onPressed: _busy ? null : _newCustomer,
                child: const Text('Naya Customer'),
              ),
            ],
          ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Cash (Rs.)',
          controller: _cash,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppTextField(
          label: 'Online (Rs.)',
          controller: _online,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        TextButton(onPressed: _fullCash, child: const Text('Pura bill Cash')),
        if (allocation != null) ...[
          AppAmountRow(label: 'Bill se wasool', amount: allocation.salePaid),
          AppAmountRow(label: 'Purani wasooli', amount: allocation.recovered),
          AppAmountRow(label: 'Naya udhar', amount: allocation.newDue),
          AppAmountRow(
            label: 'Kul baqi udhar',
            amount: allocation.customerDue,
            strong: true,
          ),
        ] else
          const Text('Raqam aur customer selection check karein.'),
        const SizedBox(height: AppSpacing.md),
        for (final entry in _commissions.entries)
          ListTile(
            title: Text(entry.value.name),
            subtitle: Text('Rs. ${Money.format(entry.value.amount)}'),
            trailing: IconButton(
              icon: const Icon(LucideIcons.x),
              onPressed: () => setState(() => _commissions.remove(entry.key)),
            ),
          ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _addPainter,
          icon: const Icon(LucideIcons.plus),
          label: const Text('Painter Commission'),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Sale Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _busy || allocation == null ? null : _save,
        ),
      ],
    );
  }
}
