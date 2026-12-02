import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/account.dart';

enum HistoryAction { edit, deactivate }

class AccountHistory extends StatelessWidget {
  const AccountHistory({
    super.key,
    required this.account,
    required this.history,
    required this.canManage,
  });

  final Account account;
  final Future<List<AccountTransaction>> history;
  final bool canManage;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<AccountTransaction>>(
    future: history,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const AppErrorState(message: 'Hisaab load nahi hua.');
      }
      if (!snapshot.hasData) {
        return const AppLoading();
      }
      final transactions = snapshot.data!;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Mojooda balance'),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Rs. ${Money.format(account.balance)}',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: account.balance < 0
                          ? AppColors.error
                          : AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (canManage) ...[
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Edit Karein',
                    icon: Icons.edit_outlined,
                    style: AppButtonStyle.secondary,
                    onPressed: !account.active
                        ? null
                        : () => Navigator.pop(context, HistoryAction.edit),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppButton(
                    label: 'Account Hatayein',
                    icon: LucideIcons.trash2,
                    style: AppButtonStyle.text,
                    onPressed: account.balance != 0
                        ? null
                        : () =>
                              Navigator.pop(context, HistoryAction.deactivate),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (transactions.isEmpty)
            const AppEmptyState(
              message: 'Abhi koi entry nahi hai.',
              icon: Icons.receipt_long_outlined,
            )
          else
            for (final transaction in transactions)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(AppSpacing.md),
                    leading: Icon(
                      transaction.amount >= 0
                          ? LucideIcons.arrowDownLeft
                          : LucideIcons.arrowUpRight,
                      color: transaction.amount >= 0
                          ? AppColors.primary
                          : AppColors.error,
                    ),
                    title: Text(transaction.description),
                    subtitle: Text(transaction.businessDate),
                    trailing: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'Rs. ${Money.format(transaction.amount)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: transaction.amount >= 0
                                ? AppColors.primary
                                : AppColors.error,
                          ),
                        ),
                        const Icon(LucideIcons.chevronRight, size: 16),
                      ],
                    ),
                    onTap: () => showAppBottomSheet<void>(
                      context,
                      title: 'Transaction Details',
                      builder: (context) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            transaction.description,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            'Rs. ${Money.format(transaction.amount)}',
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  color: transaction.amount >= 0
                                      ? AppColors.primary
                                      : AppColors.error,
                                ),
                          ),
                          const Divider(height: 24),
                          Text('Account: ${account.name}'),
                          const SizedBox(height: AppSpacing.sm),
                          Text('Tareekh: ${transaction.businessDate}'),
                          if (transaction.worker.isNotEmpty)
                            Text('Darj kiya: ${transaction.worker}'),
                          if (transaction.counterpart.isNotEmpty)
                            Text('Doosra account: ${transaction.counterpart}'),
                          if (transaction.reason.isNotEmpty)
                            Text('Wajah: ${transaction.reason}'),
                          const Divider(height: 24),
                          Text(
                            'Entry ke baad balance: Rs. ${Money.format(transaction.runningBalance)}',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        ],
      );
    },
  );
}
