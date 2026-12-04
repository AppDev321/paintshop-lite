import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/billing_controller.dart';
import '../../models/bill.dart';
import 'sale_cart_widgets.dart';
import '../../../subscription/data/license_lifecycle_state.dart';
import '../../../activation/data/shop_setup_service.dart';

class BillingCart extends ConsumerWidget {
  const BillingCart({
    super.key,
    required this.worker,
    required this.busy,
    required this.onChangeWorker,
    required this.onAdd,
    required this.onAddCustom,
    required this.onHeld,
    required this.onHistory,
    required this.onEdit,
    required this.onRemove,
    required this.onHold,
    required this.onPay,
  });

  final Future<ShopWorker?> worker;
  final bool busy;
  final VoidCallback onChangeWorker,
      onAdd,
      onAddCustom,
      onHeld,
      onHistory,
      onHold;
  final void Function(int, BillLine) onEdit;
  final ValueChanged<int> onRemove, onPay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(billingControllerProvider);
    final subtotal = ref.watch(billSubtotalProvider);
    final blocked = ref.watch(
      licenseLifecycleProvider.select(
        (access) => access != null && !access.canWrite,
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<ShopWorker?>(
            future: worker,
            builder: (context, snapshot) => Card(
              child: ListTile(
                leading: const Icon(LucideIcons.userRound),
                title: Text(snapshot.data?.name ?? 'Worker select karein'),
                subtitle: const Text('Bill banane wala'),
                trailing: const Icon(LucideIcons.chevronRight),
                onTap: busy || blocked ? null : onChangeWorker,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Maal Add',
                  icon: LucideIcons.plus,
                  onPressed: busy || blocked ? null : onAdd,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton(
                  label: 'Custom Maal',
                  style: AppButtonStyle.secondary,
                  onPressed: busy || blocked ? null : onAddCustom,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: busy || blocked ? null : onHeld,
                  icon: const Icon(LucideIcons.circlePause),
                  label: const Text('Ruki hui sales'),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: busy ? null : onHistory,
                  icon: const Icon(LucideIcons.history),
                  label: const Text('Sales history'),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: lines.isEmpty
                ? AppEmptyState(
                    message: blocked
                        ? 'Nayi sale band hai. Purani sales history dekh sakte hain.'
                        : 'Sale mein maal add karein.',
                    icon: LucideIcons.receiptText,
                  )
                : ListView.separated(
                    itemCount: lines.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (context, index) {
                      final line = lines[index];
                      return SaleLineCard(
                        line: line,
                        onEdit: busy || blocked
                            ? null
                            : () => onEdit(index, line),
                        onRemove: busy || blocked
                            ? null
                            : () {
                                onRemove(index);
                              },
                      );
                    },
                  ),
          ),
          const SizedBox(height: AppSpacing.md),
          SaleCartFooter(
            count: lines.length,
            total: subtotal,
            onHold: busy || blocked ? null : onHold,
            onPay: busy || blocked || lines.isEmpty
                ? null
                : () => onPay(subtotal),
          ),
        ],
      ),
    );
  }
}
