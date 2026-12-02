import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../products/models/product_item.dart';
import '../../controllers/billing_controller.dart';
import '../../models/bill.dart';
import '../widgets/bill_line_form.dart';
import 'bill_details_screen.dart';
import '../widgets/bill_payment_form.dart';
import '../widgets/bill_product_picker.dart';
import '../widgets/held_bill_card.dart';

class BillingScreen extends ConsumerStatefulWidget {
  const BillingScreen({super.key});
  @override
  ConsumerState<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends ConsumerState<BillingScreen> {
  bool _busy = false;
  BillPaymentInput? _lastPayment;
  BillingController get _controller =>
      ref.read(billingControllerProvider.notifier);

  Future<void> _add({bool custom = false}) async {
    ProductItem? product;
    if (!custom) {
      product = await showAppBottomSheet<ProductItem>(
        context,
        title: 'Maal Select Karein',
        builder: (_) => BillProductPicker(search: _controller.search),
      );
      if (product == null || !mounted) {
        return;
      }
    }
    final line = await showAppBottomSheet<BillLine>(
      context,
      title: 'Maal Add Karein',
      builder: (_) => BillLineForm(product: product),
    );
    if (line != null && mounted) {
      _lastPayment = null;
      _controller.add(line);
    }
  }

  Future<void> _edit(int index, BillLine old) async {
    final line = await showAppBottomSheet<BillLine>(
      context,
      title: 'Maal Edit Karein',
      builder: (_) => BillLineForm(line: old),
    );
    if (line != null && mounted) {
      _lastPayment = null;
      _controller.edit(index, line);
    }
  }

  Future<void> _pay(int subtotal) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      var options = await _controller.options();
      if (!mounted) {
        return;
      }
      if (options.missingOpenings.isNotEmpty) {
        final opening = await showAppBottomSheet<Map<String, int>>(
          context,
          title: 'Aaj Ka Opening Balance',
          builder: (_) => DailyOpeningForm(accounts: options.missingOpenings),
        );
        if (opening == null || !mounted) {
          return;
        }
        await runAppProgress<bool>(
          context,
          message: 'Opening save ho raha hai...',
          action: () async {
            await _controller.openDay(opening);
            return true;
          },
        );
        options = await _controller.options();
      }
      if (!mounted) {
        return;
      }
      final payment = await showAppBottomSheet<BillPaymentInput>(
        context,
        title: 'Payment',
        builder: (_) => BillPaymentForm(
          subtotal: subtotal,
          accounts: options.accounts,
          initial: _lastPayment,
        ),
      );
      if (payment == null || !mounted) {
        return;
      }
      _lastPayment = payment;
      final bill = await runAppProgress<BillSummary>(
        context,
        message: 'Bill save ho raha hai...',
        action: () => _controller.save(payment),
      );
      _lastPayment = null;
      if (mounted) {
        await showAppBottomSheet<void>(
          context,
          title: 'Bill Ban Gaya',
          builder: (_) => _BillSummaryView(bill: bill, saved: true),
        );
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(
          context,
          BillingController.errorMessage(error),
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _hold() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await runAppProgress<bool>(
        context,
        message: 'Bill hold ho raha hai...',
        action: () async {
          await _controller.hold();
          return true;
        },
      );
      _lastPayment = null;
      if (mounted) {
        showAppMessage(context, 'Bill hold ho gaya.');
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(
          context,
          BillingController.errorMessage(error),
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _held() async {
    if (_busy) {
      return;
    }
    if (ref.read(billingControllerProvider).isNotEmpty) {
      showAppMessage(context, 'Pehle current bill save ya hold karein.');
      return;
    }
    final future = _controller.heldBills();
    final id = await showAppBottomSheet<String>(
      context,
      title: 'Hold Bills',
      builder: (_) => FutureBuilder<List<HeldBillSummary>>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const AppErrorState(message: 'Hold bills load nahi huay.');
          }
          if (!snapshot.hasData) {
            return const AppLoading();
          }
          if (snapshot.data!.isEmpty) {
            return const AppEmptyState(message: 'Koi hold bill nahi hai.');
          }
          final bills = snapshot.data!;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${bills.length} hold bills',
                style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: AppSpacing.md),
              for (final bill in bills) ...[
                HeldBillCard(
                  bill: bill,
                  onTap: () => Navigator.pop(context, bill.id),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
            ],
          );
        },
      ),
    );
    if (id == null || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await _controller.resume(id);
      _lastPayment = null;
    } catch (error) {
      if (mounted) {
        showAppMessage(
          context,
          BillingController.errorMessage(error),
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _history() async {
    final bills = ref.read(recentBillsProvider.future);
    await showAppBottomSheet<void>(
      context,
      title: 'Purane Bills',
      builder: (_) => FutureBuilder<List<BillSummary>>(
        future: bills,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const AppErrorState(message: 'Bills load nahi huay.');
          }
          if (!snapshot.hasData) {
            return const AppLoading();
          }
          if (snapshot.data!.isEmpty) {
            return const AppEmptyState(message: 'Abhi koi bill nahi hai.');
          }
          return Column(
            children: [
              for (final bill in snapshot.data!)
                ListTile(
                  title: Text(bill.number),
                  subtitle: Text(
                    [
                      bill.date,
                      bill.customer,
                    ].where((v) => v.isNotEmpty).join(' · '),
                  ),
                  trailing: Text('Rs. ${Money.format(bill.total)}'),
                  onTap: () => openBillDetails(context, bill.id),
                ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lines = ref.watch(billingControllerProvider);
    final subtotal = lines.fold<int>(0, (sum, line) => sum + line.total);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Maal Add',
                  icon: LucideIcons.plus,
                  onPressed: _busy ? null : () => _add(),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton(
                  label: 'Custom Maal',
                  style: AppButtonStyle.secondary,
                  onPressed: _busy ? null : () => _add(custom: true),
                ),
              ),
              IconButton(
                tooltip: 'Purane Bills',
                icon: const Icon(LucideIcons.history),
                onPressed: _busy ? null : _history,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy ? null : _held,
              icon: const Icon(LucideIcons.circlePause),
              label: const Text('Hold Bills'),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: lines.isEmpty
                ? const AppEmptyState(
                    message: 'Bill mein maal add karein.',
                    icon: LucideIcons.receiptText,
                  )
                : ListView.separated(
                    itemCount: lines.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (context, index) {
                      final line = lines[index];
                      return Card(
                        child: ListTile(
                          contentPadding: const EdgeInsets.only(
                            left: AppSpacing.md,
                            right: AppSpacing.xs,
                          ),
                          title: Text(line.product.name),
                          subtitle: Text(
                            '${line.quantityText} ${line.product.unit} × Rs. ${Money.format(line.rate)}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Rs. ${Money.format(line.total)}',
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              IconButton(
                                icon: const Icon(LucideIcons.trash2, size: 20),
                                tooltip: 'Maal hatayein',
                                onPressed: _busy
                                    ? null
                                    : () {
                                        _lastPayment = null;
                                        _controller.remove(index);
                                      },
                              ),
                            ],
                          ),
                          onTap: _busy ? null : () => _edit(index, line),
                        ),
                      );
                    },
                  ),
          ),
          const Divider(),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kul raqam',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      '${lines.length} items',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Text(
                'Rs. ${Money.format(subtotal)}',
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              if (lines.isNotEmpty) ...[
                AppButton(
                  label: 'Hold',
                  icon: LucideIcons.pause,
                  style: AppButtonStyle.secondary,
                  onPressed: _busy ? null : _hold,
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(
                child: AppButton(
                  label: 'Payment',
                  icon: LucideIcons.wallet,
                  fullWidth: true,
                  onPressed: _busy || lines.isEmpty
                      ? null
                      : () => _pay(subtotal),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BillSummaryView extends StatelessWidget {
  const _BillSummaryView({required this.bill, this.saved = false});
  final BillSummary bill;
  final bool saved;

  Widget _amount(
    BuildContext context,
    String label,
    int amount, {
    bool due = false,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            'Rs. ${Money.format(amount)}',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: due && amount > 0 ? theme.colorScheme.error : null,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (saved)
          Center(
            child: CircleAvatar(
              radius: 28,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(
                LucideIcons.check,
                size: 32,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        Text(
          bill.number,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        Text(
          bill.date,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
        if (bill.customer.isNotEmpty)
          Text(bill.customer, textAlign: TextAlign.center),
        const SizedBox(height: AppSpacing.lg),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              children: [
                Text('Kul raqam', style: theme.textTheme.bodyMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Rs. ${Money.format(bill.total)}',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                const Divider(),
                _amount(context, 'Wasool', bill.paid),
                _amount(context, 'Baqi udhaar', bill.due, due: true),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (saved) ...[
          AppButton(
            label: 'Bill Details',
            icon: LucideIcons.receiptText,
            style: AppButtonStyle.secondary,
            fullWidth: true,
            onPressed: () => openBillDetails(context, bill.id),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        AppButton(
          label: saved ? 'Agla Bill' : 'Band Karein',
          icon: saved ? LucideIcons.plus : LucideIcons.check,
          fullWidth: true,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}
