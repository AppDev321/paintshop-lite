import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/accounts_controller.dart';

class AccountActions extends StatelessWidget {
  const AccountActions({
    super.key,
    required this.state,
    required this.onInitialize,
    required this.onAdd,
    required this.onTransfer,
    required this.onTransferHistory,
    required this.onAdjust,
    required this.onOwnerFunds,
  });

  final AccountsState state;
  final VoidCallback onInitialize;
  final VoidCallback onAdd;
  final VoidCallback onTransfer;
  final VoidCallback onTransferHistory;
  final VoidCallback onAdjust;
  final VoidCallback onOwnerFunds;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!state.cashReady) ...[
        AppButton(
          label: 'Cash accounts tayyar karein',
          icon: Icons.account_balance_wallet_outlined,
          style: AppButtonStyle.secondary,
          fullWidth: true,
          onPressed: state.busy ? null : onInitialize,
        ),
        const SizedBox(height: AppSpacing.md),
      ],
      Row(
        children: [
          Expanded(
            child: AppButton(
              label: 'Naya Account',
              icon: Icons.add,
              fullWidth: true,
              onPressed: state.busy || !state.isOwner ? null : onAdd,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: AppButton(
              label: 'Raqam Transfer',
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
              label: 'Balance Adjustment',
              icon: Icons.tune,
              style: AppButtonStyle.secondary,
              fullWidth: true,
              onPressed: state.busy ? null : onAdjust,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: AppButton(
              label: 'Malik Ki Raqam',
              icon: Icons.account_balance_wallet_outlined,
              style: AppButtonStyle.secondary,
              fullWidth: true,
              onPressed: state.busy ? null : onOwnerFunds,
            ),
          ),
        ],
      ),
      AppButton(
        label: 'Transfer History',
        icon: Icons.history,
        style: AppButtonStyle.text,
        onPressed: state.busy ? null : onTransferHistory,
      ),
      if (state.cashReady)
        Align(
          alignment: Alignment.centerRight,
          child: AppButton(
            label: 'Cash accounts check karein',
            icon: Icons.refresh,
            style: AppButtonStyle.text,
            onPressed: state.busy ? null : onInitialize,
          ),
        ),
    ],
  );
}
