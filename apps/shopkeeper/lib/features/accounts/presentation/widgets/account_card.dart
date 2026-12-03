import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../models/account.dart';

class AccountCard extends StatelessWidget {
  const AccountCard({super.key, required this.account, this.onTap});
  final Account account;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: colors.primaryContainer,
                  foregroundColor: colors.primary,
                  child: Icon(switch (account.category) {
                    'bank' => Icons.account_balance_outlined,
                    'wallet' => Icons.phone_android,
                    'personal' => Icons.savings_outlined,
                    _ => Icons.account_balance_wallet_outlined,
                  }),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(account.name, style: theme.textTheme.titleSmall),
                      if (!account.active)
                        Text('Band', style: theme.textTheme.bodySmall),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Rs. ${Money.format(account.balance)}',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: account.balance < 0
                              ? colors.error
                              : account.balance == 0
                              ? colors.onSurfaceVariant
                              : colors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
