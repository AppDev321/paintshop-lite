import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../models/account.dart';

class AccountCard extends StatelessWidget {
  const AccountCard({
    super.key,
    required this.account,
    this.onTap,
    this.onEdit,
  });

  final Account account;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Card(
      child: ListTile(
        leading: Icon(
          switch (account.category) {
            'bank' => Icons.account_balance_outlined,
            'wallet' => Icons.phone_android,
            'personal' => Icons.savings_outlined,
            _ => Icons.account_balance_wallet_outlined,
          },
          color: AppColors.primary,
        ),
        title: Text(account.name),
        subtitle: Text(
          account.active ? 'Active' : 'Band',
          style: TextStyle(
            color: account.active ? AppColors.success : AppColors.textSecondary,
          ),
        ),
        trailing: Text(
          'Rs. ${Money.format(account.balance)}',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: account.balance < 0 ? AppColors.error : AppColors.textPrimary,
          ),
        ),
        onTap: onTap,
        onLongPress: onEdit,
      ),
    ),
  );
}
