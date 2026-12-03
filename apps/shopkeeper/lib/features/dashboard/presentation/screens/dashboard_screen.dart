import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/data/billing_repository.dart';
import '../../../billing/presentation/widgets/bill_payment_form.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool _checking = false;
  bool _prompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkOpening());
  }

  Future<void> _checkOpening() async {
    if (!mounted || _checking || _prompted) return;
    _checking = true;
    try {
      final repo = ref.read(billingRepositoryProvider);
      final accounts = await repo.openingAccounts();
      final workerBalance = await repo.workerOpeningBalance();
      if (!mounted) return;
      if (accounts.isEmpty) {
        _prompted = true;
        return;
      }
      _prompted = true;
      final input = await showAppBottomSheet<DailyOpeningInput>(
        context,
        title: 'Shop Opening',
        heightFactor: .85,
        builder: (_) =>
            DailyOpeningForm(accounts: accounts, workerBalance: workerBalance),
      );
      if (input == null || !mounted) {
        _prompted = false;
        return;
      }
      await ref
          .read(billingRepositoryProvider)
          .openDay(input.amounts, reason: input.reason);
      if (mounted) showAppMessage(context, 'Aaj ki opening save ho gayi.');
    } catch (error) {
      _prompted = false;
      if (mounted) {
        final message = error is StateError
            ? error.message.toString()
            : error is FormatException
            ? error.message
            : 'Opening save nahi ho saki. Dobara koshish karein.';
        showAppMessage(context, message, isError: true);
      }
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppButton(
          label: 'Nayi Sale',
          icon: LucideIcons.receiptText,
          fullWidth: true,
          onPressed: () => context.go('/bills'),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Aaj Ka Hisaab',
          icon: LucideIcons.calendarDays,
          style: AppButtonStyle.secondary,
          fullWidth: true,
          onPressed: () => context.go('/daily'),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Maal Aur Rate',
          icon: LucideIcons.package,
          style: AppButtonStyle.secondary,
          fullWidth: true,
          onPressed: () => context.go('/products'),
        ),
      ],
    ),
  );
}
