import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/accounts_controller.dart';

class AccountActions extends StatelessWidget {
  const AccountActions({
    super.key,
    required this.state,
    required this.onAdd,
    required this.onTransfer,
    required this.onTransferHistory,
    required this.onAdjust,
    required this.onOwnerFunds,
  });

  final AccountsState state;
  final VoidCallback onAdd;
  final VoidCallback onTransfer;
  final VoidCallback onTransferHistory;
  final VoidCallback onAdjust;
  final VoidCallback onOwnerFunds;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Raqam ka len den', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: AppSpacing.sm),
      Row(
        children: [
          Expanded(
            child: AppButton(
              label: 'Owner Funds',
              icon: Icons.account_balance_wallet_outlined,
              style: AppButtonStyle.secondary,
              fullWidth: true,
              onPressed: state.busy ? null : onOwnerFunds,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: AppButton(
              label: 'Transfer',
              icon: Icons.swap_horiz,
              style: AppButtonStyle.secondary,
              fullWidth: true,
              onPressed: state.busy ? null : onTransfer,
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
      Row(
        children: [
          Expanded(
            child: AppButton(
              label: 'Adjustment',
              icon: Icons.tune,
              style: AppButtonStyle.secondary,
              fullWidth: true,
              onPressed: state.busy ? null : onAdjust,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: AppButton(
              label: 'Transfer History',
              icon: Icons.history,
              style: AppButtonStyle.secondary,
              fullWidth: true,
              onPressed: state.busy ? null : onTransferHistory,
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.lg),
      const Divider(),
      const SizedBox(height: AppSpacing.sm),
      Row(
        children: [
          Expanded(
            child: Text(
              'Mere Accounts',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          AppButton(
            label: 'Naya Account',
            icon: Icons.add,
            style: AppButtonStyle.text,
            onPressed: state.busy || !state.isOwner ? null : onAdd,
          ),
        ],
      ),
    ],
  );
}
