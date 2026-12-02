import 'package:material_ui/material_ui.dart';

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
                    onPressed: () => Navigator.pop(context, HistoryAction.edit),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppButton(
                    label: 'Band Karein',
                    icon: Icons.block,
                    style: AppButtonStyle.text,
                    onPressed: () => Navigator.pop(
                      context, HistoryAction.deactivate,
                    ),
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
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(transaction.description),
                subtitle: Text(transaction.businessDate),
                trailing: Text('Rs. ${Money.format(transaction.amount)}'),
              ),
        ],
      );
    },
  );
}
