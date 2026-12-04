import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/billing_controller.dart';
import '../../models/bill.dart';
import '../../../products/data/products_repository.dart';
import '../../../dashboard/controllers/dashboard_controller.dart';
import '../widgets/bill_correction_form.dart';
import '../widgets/cancel_bill_form.dart';
import '../widgets/receipt_summary_card.dart';
import '../widgets/receipt_items_card.dart';
import '../widgets/receipt_history.dart';
import '../widgets/receipt_export_actions.dart';

final billReceiptProvider = FutureProvider.autoDispose
    .family<BillReceipt, String>(
      (ref, id) => ref.watch(billRecordsControllerProvider).receipt(id),
    );

Future<void> openBillDetails(BuildContext context, String id) => Navigator.of(
  context,
  rootNavigator: true,
).push<void>(MaterialPageRoute(builder: (_) => BillDetailsScreen(billId: id)));

class BillDetailsScreen extends ConsumerWidget {
  const BillDetailsScreen({super.key, required this.billId});
  final String billId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipt = ref.watch(billReceiptProvider(billId));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sale Details'),
        actions: [
          if (receipt.asData != null &&
              !receipt.asData!.value.summary.cancelled &&
              receipt.asData!.value.returns.isEmpty)
            IconButton(
              tooltip: 'Sale correction',
              icon: const Icon(LucideIcons.pencil),
              onPressed: () async {
                final bill = receipt.asData!.value;
                final products = ref.read(productsRepositoryProvider);
                final input = await showAppBottomSheet<BillDiscountCorrection>(
                  context,
                  title: 'Sale Correction',
                  heightFactor: .90,
                  scrollContent: false,
                  builder: (_) => BillCorrectionForm(
                    bill: bill,
                    search: (query) => products.search(query, activeOnly: true),
                    create: (input) => products.save(input),
                  ),
                );
                if (input == null || !context.mounted) {
                  return;
                }
                try {
                  await runAppProgress<bool>(
                    context,
                    message: 'Sale update ho rahi hai...',
                    action: () async {
                      await ref
                          .read(billRecordsControllerProvider)
                          .correctBill(
                            billId,
                            bill.version,
                            input.discount,
                            lines: input.lines,
                            additional: input.additional,
                            refund: input.refund,
                            reason: input.reason,
                          );
                      return true;
                    },
                  );
                  if (context.mounted) {
                    ref.invalidate(billReceiptProvider(billId));
                    ref.invalidate(recentBillsProvider);
                    ref.invalidate(dashboardProvider);
                  }
                } catch (error) {
                  if (context.mounted) {
                    showAppMessage(
                      context,
                      error is StateError
                          ? error.message.toString()
                          : error is FormatException
                          ? error.message
                          : 'Sale update nahi hui.',
                      isError: true,
                    );
                  }
                }
              },
            ),
          if (receipt.asData != null &&
              !receipt.asData!.value.summary.cancelled &&
              receipt.asData!.value.returns.isEmpty &&
              receipt.asData!.value.summary.paid == 0 &&
              receipt.asData!.value.commissions.isEmpty)
            IconButton(
              tooltip: 'Sale cancel karein',
              icon: const Icon(LucideIcons.x),
              onPressed: () async {
                final bill = receipt.asData!.value;
                final reason = await showAppBottomSheet<String>(
                  context,
                  title: 'Sale Cancel Karein',
                  builder: (_) => const CancelBillForm(),
                );
                if (reason == null || !context.mounted) return;
                try {
                  await ref
                      .read(billRecordsControllerProvider)
                      .cancelBill(billId, bill.version, reason);
                  if (context.mounted) {
                    ref.invalidate(billReceiptProvider(billId));
                  }
                } catch (e) {
                  if (context.mounted) {
                    showAppMessage(
                      context,
                      BillingController.errorMessage(e),
                      isError: true,
                    );
                  }
                }
              },
            ),
        ],
      ),
      body: SafeArea(
        child: receipt.when(
          loading: () => const AppLoading(),
          error: (_, _) => AppErrorState(
            message: 'Sale load nahi hui.',
            onRetry: () => ref.invalidate(billReceiptProvider(billId)),
          ),
          data: (bill) => ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              ReceiptSummaryCard(bill: bill),
              const SizedBox(height: AppSpacing.sm),
              ReceiptItemsCard(bill: bill),
              const SizedBox(height: AppSpacing.sm),
              ReceiptHistory(bill: bill),
              const SizedBox(height: AppSpacing.md),
              ReceiptExportActions(bill: bill),
            ],
          ),
        ),
      ),
    );
  }
}

