import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../products/models/product_item.dart';
import '../../controllers/billing_controller.dart';
import '../../models/bill.dart';
import '../widgets/bill_line_form.dart';
import '../widgets/bill_payment_form.dart';
import '../widgets/bill_product_picker.dart';

class BillingScreen extends ConsumerStatefulWidget {
  const BillingScreen({super.key});
  @override
  ConsumerState<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends ConsumerState<BillingScreen> {
  bool _busy = false;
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
        builder: (_) =>
            BillPaymentForm(subtotal: subtotal, accounts: options.accounts),
      );
      if (payment == null || !mounted) {
        return;
      }
      final bill = await runAppProgress<BillSummary>(
        context,
        message: 'Bill save ho raha hai...',
        action: () => _controller.save(payment),
      );
      if (mounted) {
        await showAppBottomSheet<void>(
          context,
          title: 'Bill Ban Gaya',
          builder: (_) => _BillSummaryView(bill: bill),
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
                  subtitle: Text('${bill.date} · ${bill.customer}'),
                  trailing: Text('Rs. ${Money.format(bill.total)}'),
                  onTap: () => showAppBottomSheet<void>(
                    context,
                    title: 'Bill',
                    builder: (_) => _BillSummaryView(bill: bill),
                  ),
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
                  icon: Icons.add,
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
                icon: const Icon(Icons.history),
                onPressed: _busy ? null : _history,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: lines.isEmpty
                ? const AppEmptyState(
                    message: 'Bill mein maal add karein.',
                    icon: Icons.receipt_long_outlined,
                  )
                : ListView.separated(
                    itemCount: lines.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final line = lines[index];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(line.product.name),
                        subtitle: Text(
                          '${line.quantityText} ${line.product.unit} × Rs. ${Money.format(line.rate)}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Rs. ${Money.format(line.total)}'),
                            IconButton(
                              icon: const Icon(Icons.close),
                              tooltip: 'Maal hatayein',
                              onPressed: _busy
                                  ? null
                                  : () => _controller.remove(index),
                            ),
                          ],
                        ),
                        onTap: _busy ? null : () => _edit(index, line),
                      );
                    },
                  ),
          ),
          const Divider(),
          Text(
            'Total: Rs. ${Money.format(subtotal)}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: 'Payment',
            icon: Icons.payments_outlined,
            fullWidth: true,
            onPressed: _busy || lines.isEmpty ? null : () => _pay(subtotal),
          ),
        ],
      ),
    );
  }
}

class _BillSummaryView extends StatelessWidget {
  const _BillSummaryView({required this.bill});
  final BillSummary bill;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(bill.number, style: Theme.of(context).textTheme.titleLarge),
      Text(bill.date),
      if (bill.customer.isNotEmpty) Text(bill.customer),
      const Divider(),
      Text('Total: Rs. ${Money.format(bill.total)}'),
      Text('Wasool: Rs. ${Money.format(bill.paid)}'),
      Text('Udhaar: Rs. ${Money.format(bill.due)}'),
      const SizedBox(height: AppSpacing.lg),
      AppButton(
        label: 'Theek Hai',
        icon: Icons.check,
        fullWidth: true,
        onPressed: () => Navigator.pop(context),
      ),
    ],
  );
}
