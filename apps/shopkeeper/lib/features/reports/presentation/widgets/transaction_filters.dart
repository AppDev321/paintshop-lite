import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../billing/models/lite_payment.dart';
import '../../models/lite_report.dart';
import 'transaction_labels.dart';

class TransactionFilters extends StatelessWidget {
  const TransactionFilters({
    super.key,
    required this.type,
    required this.method,
    required this.onTypeChanged,
    required this.onMethodChanged,
    required this.onReset,
  });

  final LiteTransactionType? type;
  final PaymentMethod? method;
  final ValueChanged<LiteTransactionType?> onTypeChanged;
  final ValueChanged<PaymentMethod?> onMethodChanged;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = type != null || method != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Len den ki qisam', style: theme.textTheme.labelLarge),
            ),
            if (active)
              TextButton(
                onPressed: onReset,
                child: const Text('Reset'),
              ),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final value in <LiteTransactionType?>[
                null, ...LiteTransactionType.values,
              ])
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: ChoiceChip(
                    label: Text(value == null ? 'Sab qisam' : liteTransactionLabel(value)),
                    selected: type == value,
                    onSelected: (_) {
                      if (type != value) onTypeChanged(value);
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            for (final value in <PaymentMethod?>[
              null, PaymentMethod.cash, PaymentMethod.online,
            ])
              ChoiceChip(
                label: Text(value == null ? 'Sab payments' :
                    value == PaymentMethod.cash ? 'Cash' : 'Online'),
                selected: method == value,
                onSelected: (_) {
                  if (method != value) onMethodChanged(value);
                },
              ),
          ],
        ),
      ],
    );
  }
}
