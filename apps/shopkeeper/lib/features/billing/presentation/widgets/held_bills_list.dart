import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/billing_controller.dart';
import '../../models/bill.dart';
import 'held_bill_card.dart';

class HeldBillsList extends StatefulWidget {
  const HeldBillsList({super.key, required this.load, required this.delete});
  final Future<List<HeldBillSummary>> Function() load;
  final Future<void> Function(String) delete;

  @override
  State<HeldBillsList> createState() => _HeldBillsListState();
}

class _HeldBillsListState extends State<HeldBillsList> {
  late Future<List<HeldBillSummary>> _future = widget.load();
  bool _busy = false;

  Future<void> _delete(HeldBillSummary bill) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final confirmed = await showAppConfirmation(
        context,
        title: 'Hold bill delete karein?',
        message: 'Yeh incomplete bill list se hat jayega.',
        confirmLabel: 'Delete',
        destructive: true,
      );
      if (!confirmed || !mounted) {
        return;
      }
      await runAppProgress<bool>(
        context,
        message: 'Bill delete ho raha hai...',
        action: () async {
          await widget.delete(bill.id);
          return true;
        },
      );
      if (mounted) {
        setState(() => _future = widget.load());
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(
          context,
          BillingController.errorMessage(error),
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<HeldBillSummary>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const AppLoading();
      }
      if (snapshot.hasError) {
        return AppErrorState(
          message: 'Hold bills load nahi huay.',
          onRetry: () => setState(() => _future = widget.load()),
        );
      }
      final bills = snapshot.data ?? [];
      if (bills.isEmpty) {
        return const AppEmptyState(message: 'Koi hold bill nahi hai.');
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${bills.length} hold bills',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          for (final bill in bills) ...[
            HeldBillCard(
              bill: bill,
              onTap: () {
                if (!_busy) {
                  Navigator.pop(context, bill.id);
                }
              },
              onDelete: () => _delete(bill),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      );
    },
  );
}
