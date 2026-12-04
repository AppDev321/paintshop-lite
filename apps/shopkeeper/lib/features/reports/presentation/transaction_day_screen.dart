import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/lite_repository_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/shop_date_time.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../billing/models/lite_payment.dart';
import '../models/lite_report.dart';
import 'widgets/lite_transaction_history.dart';
import 'widgets/transaction_labels.dart';

class TransactionDayScreen extends ConsumerStatefulWidget {
  const TransactionDayScreen({
    super.key,
    required this.day,
    this.type,
    this.method,
  });

  final String day;
  final LiteTransactionType? type;
  final PaymentMethod? method;

  @override
  ConsumerState<TransactionDayScreen> createState() => _TransactionDayScreenState();
}

class _TransactionDayScreenState extends ConsumerState<TransactionDayScreen> {
  Future<List<LiteTransaction>>? _history;

  Future<List<LiteTransaction>> _load(int offset) =>
      ref.read(liteReportsRepositoryProvider).history(
        widget.day, widget.day,
        type: widget.type, method: widget.method, offset: offset, limit: 51,
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(shopDateTime(widget.day))),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Din ka len den', style: Theme.of(context).textTheme.titleMedium),
            if (widget.type != null || widget.method != null)
              Text([
                if (widget.type != null) liteTransactionLabel(widget.type!),
                if (widget.method != null)
                  widget.method == PaymentMethod.cash ? 'Cash' : 'Online',
              ].join(' · '), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: FutureBuilder<List<LiteTransaction>>(
                future: _history ??= _load(0),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return AppErrorState(
                      message: 'Len den load nahi hua.',
                      onRetry: () => setState(() => _history = _load(0)),
                    );
                  }
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const AppLoading();
                  }
                  return LiteTransactionHistory(
                    key: ObjectKey(snapshot.data),
                    initial: snapshot.data ?? [],
                    load: _load,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
