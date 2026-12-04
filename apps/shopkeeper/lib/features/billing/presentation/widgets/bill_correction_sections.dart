import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_amount_row.dart';
import '../../models/bill.dart';
import 'bill_status_chip.dart';

class CorrectionBillHeader extends StatelessWidget {
  const CorrectionBillHeader({super.key, required this.bill});

  final BillReceipt bill;

  @override
  Widget build(BuildContext context) => _CorrectionCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                bill.summary.number,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            BillStatusChip(bill: bill.summary),
          ],
        ),
        Text(
          bill.summary.customer.isEmpty
              ? 'Cash customer'
              : bill.summary.customer,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}

class CorrectionItems extends StatelessWidget {
  const CorrectionItems({
    super.key,
    required this.lines,
    required this.onAdd,
    required this.onCustom,
    required this.onEdit,
    required this.onRemove,
  });

  final List<BillLine> lines;
  final VoidCallback? onAdd, onCustom;
  final ValueChanged<int> onEdit, onRemove;

  @override
  Widget build(BuildContext context) => _CorrectionCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Maal aur rate (${lines.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: AppSpacing.xs),
        for (var i = 0; i < lines.length; i++) ...[
          _CorrectionItem(
            line: lines[i],
            onEdit: () => onEdit(i),
            onRemove: () => onRemove(i),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            TextButton.icon(
              onPressed: onAdd,
              icon: const Icon(LucideIcons.plus),
              label: const Text('Maal Add'),
            ),
            TextButton(
              onPressed: onCustom,
              child: const Text('Custom Maal'),
            ),
          ],
        ),
      ],
    ),
  );
}

class _CorrectionItem extends StatelessWidget {
  const _CorrectionItem({
    required this.line,
    required this.onEdit,
    required this.onRemove,
  });

  final BillLine line;
  final VoidCallback onEdit, onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.only(left: AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
      ),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.product.name, style: theme.textTheme.titleSmall),
                  Text(
                    '${line.quantityText} ${line.product.unit} × Rs. ${Money.format(line.rate)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    'Rs. ${Money.format(line.total)}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Maal edit karein',
            onPressed: onEdit,
            icon: const Icon(LucideIcons.pencil, size: 20),
          ),
          IconButton(
            tooltip: 'Maal hata dein',
            onPressed: onRemove,
            icon: const Icon(
              LucideIcons.trash2,
              size: 20,
              color: AppColors.errorText,
            ),
          ),
        ],
      ),
    );
  }
}

class CorrectionTotals extends StatelessWidget {
  const CorrectionTotals({
    super.key,
    required this.previousTotal,
    required this.subtotal,
    required this.previousPaid,
    required this.total,
  });

  final int previousTotal, subtotal, previousPaid;
  final int? total;

  @override
  Widget build(BuildContext context) {
    final updated = total;
    final difference = updated == null ? 0 : updated - previousTotal;
    final color = difference < 0
        ? AppColors.warningText
        : AppColors.primary;
    return _CorrectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Bill ka hisaab', style: Theme.of(context).textTheme.titleSmall),
          AppAmountRow(label: 'Pehle ka bill', amount: previousTotal),
          AppAmountRow(label: 'Maal ka subtotal', amount: subtotal),
          AppAmountRow(label: 'Pehle se wasool', amount: previousPaid),
          if (updated != null) ...[
            if (difference != 0)
              Align(
                alignment: Alignment.centerLeft,
                child: _CorrectionChip(
                  label: difference > 0
                      ? 'Bill mein izafa +Rs. ${Money.format(difference)}'
                      : 'Bill mein kami −Rs. ${Money.format(difference.abs())}',
                  color: color,
                  background: difference < 0
                      ? AppColors.warningSurface
                      : AppColors.primaryLight,
                ),
              ),
            AppAmountRow(
              label: 'Naya bill',
              amount: updated,
              strong: true,
              color: AppColors.primary,
            ),
          ],
        ],
      ),
    );
  }
}

class CorrectionMoney extends StatelessWidget {
  const CorrectionMoney({
    super.key,
    required this.label,
    required this.amount,
    required this.outgoing,
  });

  final String label;
  final int amount;
  final bool outgoing;

  @override
  Widget build(BuildContext context) {
    final color = outgoing ? AppColors.errorText : AppColors.successText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      decoration: BoxDecoration(
        color: outgoing ? AppColors.errorSurface : AppColors.successSurface,
        borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: AppSpacing.sm),
          _CorrectionChip(
            label: outgoing ? 'Raqam bahar' : 'Raqam andar',
            color: color,
            background: AppColors.surface,
          ),
          AppAmountRow(label: label, amount: amount, strong: true, color: color),
        ],
      ),
    );
  }
}

class CorrectionPaymentSummary extends StatelessWidget {
  const CorrectionPaymentSummary({
    super.key,
    required this.paid,
    required this.billDue,
    required this.previousCustomerDue,
    required this.customerDue,
  });

  final int paid, billDue;
  final int? previousCustomerDue, customerDue;

  @override
  Widget build(BuildContext context) => _CorrectionCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Correction ke baad',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        AppAmountRow(
          label: 'Is bill ki kul wasooli',
          amount: paid,
          color: AppColors.successText,
        ),
        AppAmountRow(
          label: 'Is bill ka baqi udhar',
          amount: billDue,
          color: billDue > 0 ? AppColors.errorText : AppColors.textSecondary,
        ),
        if (previousCustomerDue != null && customerDue != null) ...[
          AppAmountRow(
            label: 'Customer ka pehle ka kul udhar',
            amount: previousCustomerDue!,
          ),
          AppAmountRow(
            label: 'Customer ka naya kul udhar',
            amount: customerDue!,
            strong: true,
            color: customerDue! != 0
                ? AppColors.errorText
                : AppColors.successText,
          ),
        ],
      ],
    ),
  );
}

class CorrectionNotice extends StatelessWidget {
  const CorrectionNotice(this.message, {super.key, this.neutral = false});

  final String message;
  final bool neutral;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          LucideIcons.info,
          size: 18,
          color: neutral ? AppColors.textSecondary : AppColors.warningText,
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            message,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: neutral ? AppColors.textSecondary : AppColors.warningText,
            ),
          ),
        ),
      ],
    ),
  );
}

class _CorrectionCard extends StatelessWidget {
  const _CorrectionCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: child,
    ),
  );
}

class _CorrectionChip extends StatelessWidget {
  const _CorrectionChip({
    required this.label,
    required this.color,
    required this.background,
  });

  final String label;
  final Color color, background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: AppSpacing.xs,
    ),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
    ),
  );
}
