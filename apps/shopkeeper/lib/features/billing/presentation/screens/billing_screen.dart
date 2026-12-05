import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/app_widgets.dart';
import '../../../products/models/product_item.dart';
import '../../controllers/billing_controller.dart';
import '../../models/bill.dart';
import '../../models/lite_payment.dart';
import '../widgets/bill_line_form.dart';
import 'bill_history_screen.dart';
import '../widgets/lite_bill_payment_form.dart';
import '../widgets/bill_product_picker.dart';
import '../widgets/held_bills_list.dart';
import '../../../subscription/data/license_write_guard.dart';
import '../../../activation/data/shop_setup_service.dart';
import '../widgets/bill_saved_summary.dart';

import '../widgets/billing_cart.dart';
import '../../../printing/data/thermal_printer.dart';
import '../../../printing/data/thermal_receipt.dart';

class BillingScreen extends ConsumerStatefulWidget {
  const BillingScreen({super.key});
  @override
  ConsumerState<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends ConsumerState<BillingScreen> {
  bool _busy = false;
  late Future<ShopWorker?> _worker = ref
      .read(shopSetupProvider)
      .selectedWorker();
  BillingController get _controller =>
      ref.read(billingControllerProvider.notifier);

  Future<bool> _selectWorker({bool force = false}) async {
    final setup = ref.read(shopSetupProvider);
    final current = await setup.selectedWorker();
    if (!mounted) return false;
    if (current != null && !force) return true;
    final workers = await setup.loadWorkers();
    if (!mounted) return false;
    final selected = await showAppBottomSheet<ShopWorker>(
      context,
      title: 'Bill banane wala worker',
      builder: (_) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (workers.isEmpty)
            const AppEmptyState(message: 'Koi active worker nahi.'),
          for (final worker in workers)
            Card(
              child: ListTile(
                leading: Icon(
                  worker.role == 'owner'
                      ? LucideIcons.store
                      : LucideIcons.userRound,
                ),
                title: Text(worker.name),
                trailing: Icon(
                  worker.id == current?.id
                      ? LucideIcons.check
                      : LucideIcons.chevronRight,
                ),
                onTap: () => Navigator.pop(context, worker),
              ),
            ),
        ],
      ),
    );
    if (selected == null || !mounted) return false;
    await setup.selectWorker(selected.id);
    if (!mounted) return false;
    setState(() => _worker = Future.value(selected));
    return true;
  }

  Future<void> _changeWorker() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _selectWorker(force: true);
    } catch (e) {
      if (mounted) {
        showAppMessage(
          context,
          BillingController.errorMessage(e),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add({bool custom = false}) async {
    ProductItem? product;
    if (!custom) {
      product = await showAppBottomSheet<ProductItem>(
        context,
        title: 'Maal Select Karein',
        builder: (_) => BillProductPicker(
          search: _controller.search,
          create: _controller.createProduct,
        ),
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
      if (!await _selectWorker() || !mounted) return;
      final payment = await showAppBottomSheet<LiteBillPaymentInput>(
        context,
        title: 'Payment',
        heightFactor: .92,
        scrollContent: false,
        builder: (_) => LiteBillPaymentForm(
          subtotal: subtotal,
          searchPainters: _controller.painters,
          searchCustomers: _controller.customers,
          createCustomer: _controller.createCustomer,
          createPainter: _controller.createPainter,
        ),
      );
      if (payment == null || !mounted) {
        return;
      }
      final bill = await runAppProgress<BillSummary>(
        context,
        message: 'Sale save ho rahi hai...',
        action: () => _controller.save(payment),
      );
      // Printing is deliberately outside the committed financial transaction.
      if (mounted) {
        try {
          final printer = ref.read(thermalPrinterProvider);
          final settings = await printer.load();
          if (mounted && settings.autoPrint) {
            final receipt = await ref.read(billRecordsControllerProvider).receipt(bill.id);
            final sent = await printer.printLines(
              ThermalReceipt.lines(receipt, settings.widthMm), settings,
              name: 'Receipt ${bill.number}', automatic: true,
            );
            if (!sent && mounted) {
              showAppMessage(context, 'Sale save ho gayi. Print nahi hua.', isError: true);
            }
          }
        } catch (_) {
          if (mounted) {
            showAppMessage(context,
            'Sale save ho gayi. Printer settings check karein.', isError: true);
          }
        }
      }
      if (mounted) {
        await showAppBottomSheet<void>(
          context,
          title: 'Sale Save Ho Gayi',
          builder: (_) => BillSavedSummary(bill: bill, saved: true),
        );
      }
    } catch (error) {
      if (mounted) {
        if (error is LicenseWriteDenied) {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Sale ki ijazat nahi hai'),
              content: Text(error.message),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Theek hai'),
                ),
              ],
            ),
          );
        } else {
          showAppMessage(
            context,
            BillingController.errorMessage(error),
            isError: true,
          );
        }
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
      if (!await _selectWorker() || !mounted) return;
      await runAppProgress<bool>(
        context,
        message: 'Sale hold ho rahi hai...',
        action: () async {
          await _controller.hold();
          return true;
        },
      );
      if (mounted) {
        showAppMessage(context, 'Sale hold ho gayi.');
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
      showAppMessage(context, 'Pehle current sale save ya hold karein.');
      return;
    }
    final id = await showAppBottomSheet<String>(
      context,
      title: 'Ruki Hui Sales',
      builder: (_) => HeldBillsList(
        load: _controller.heldBills,
        delete: _controller.deleteHeld,
      ),
    );
    if (id == null || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await _controller.resume(id);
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
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push<void>(MaterialPageRoute(builder: (_) => const BillHistoryScreen()));
  }

  @override
  Widget build(BuildContext context) => BillingCart(
    worker: _worker,
    busy: _busy,
    onChangeWorker: _changeWorker,
    onAdd: _add,
    onAddCustom: () => _add(custom: true),
    onHeld: _held,
    onHistory: _history,
    onEdit: _edit,
    onRemove: _controller.remove,
    onHold: _hold,
    onPay: _pay,
  );
}
