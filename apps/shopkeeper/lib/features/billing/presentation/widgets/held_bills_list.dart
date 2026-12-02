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
  String? _error;

  Future<void> _delete(HeldBillSummary bill) async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    Object? deleteError;
    try {
      await widget.delete(bill.id);
    } catch (error, stack) {
      deleteError = error;
      debugPrint('Held bill delete: $error');
      debugPrintStack(stackTrace: stack);
    }
    // Reload independently: a committed deletion must not be reported as failed.
    try {
      final bills = await widget.load();
      if (!mounted) {
        return;
      }
      final stillHeld = bills.any((item) => item.id == bill.id);
      final future = Future.value(bills);
      setState(() {
        _future = future;
        _error = stillHeld
            ? (deleteError == null
                  ? 'Hold bill delete nahi hua.'
                  : BillingController.errorMessage(deleteError))
            : null;
        _busy = false;
      });
    } catch (error, stack) {
      debugPrint('Held bill refresh: $error');
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        setState(() {
          _error = 'Hold bills refresh nahi huay. Dobara list open karein.';
          _busy = false;
        });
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
          onRetry: () {
            final future = widget.load();
            setState(() {
              _error = null;
              _future = future;
            });
          },
        );
      }
      final bills = snapshot.data ?? [];
      if (bills.isEmpty && _error == null) {
        return const AppEmptyState(message: 'Koi hold bill nahi hai.');
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            Text(
              _error!,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Text(
            '${bills.length} hold bills',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          for (final bill in bills) ...[
            HeldBillCard(
              bill: bill,
              onTap: _busy ? null : () => Navigator.pop(context, bill.id),
              onDelete: _busy ? null : () => _delete(bill),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      );
    },
  );
}
