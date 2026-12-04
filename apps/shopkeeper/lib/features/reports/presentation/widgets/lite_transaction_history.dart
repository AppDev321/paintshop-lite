import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/models/lite_payment.dart';
import '../../models/lite_report.dart';

String liteTransactionLabel(LiteTransactionType type) => switch (type) {
  LiteTransactionType.sale => 'Sale',
  LiteTransactionType.billPayment => 'Bill payment',
  LiteTransactionType.recovery => 'Wasooli',
  LiteTransactionType.previousDue => 'Purana udhar',
  LiteTransactionType.commission => 'Commission',
  LiteTransactionType.painterPayment => 'Painter payment',
  LiteTransactionType.expense => 'Kharcha',
  LiteTransactionType.returned => 'Maal wapsi',
  LiteTransactionType.refund => 'Refund',
};

class LiteTransactionHistory extends StatefulWidget {
  const LiteTransactionHistory({
    super.key,
    required this.initial,
    required this.load,
  });
  final List<LiteTransaction> initial;
  final Future<List<LiteTransaction>> Function(int) load;

  @override
  State<LiteTransactionHistory> createState() => _LiteTransactionHistoryState();
}

class _LiteTransactionHistoryState extends State<LiteTransactionHistory> {
  late final _rows = [...widget.initial];
  late bool _more = _rows.length == 50;
  bool _busy = false;

  Future<void> _next() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final rows = await widget.load(_rows.length);
      if (mounted) {
        setState(() {
          _rows.addAll(rows);
          _more = rows.length == 50;
        });
      }
    } catch (_) {
      if (mounted) {
        showAppMessage(context, 'Len den load nahi hua.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_rows.isEmpty) return const AppEmptyState(message: 'Koi len den nahi.');
    final theme = Theme.of(context);
    return ListView.separated(
      itemCount: _rows.length + (_more ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, i) {
        if (i == _rows.length) {
          return TextButton(
            onPressed: _busy ? null : _next,
            child: const Text('Aur dekhein'),
          );
        }
        final row = _rows[i];
        final moneyIn =
            row.type == LiteTransactionType.billPayment ||
            row.type == LiteTransactionType.recovery;
        final moneyOut =
            row.type == LiteTransactionType.expense ||
            row.type == LiteTransactionType.painterPayment ||
            row.type == LiteTransactionType.refund;
        final color = moneyIn
            ? theme.colorScheme.primary
            : moneyOut
            ? theme.colorScheme.error
            : theme.colorScheme.onSurface;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(row.description, style: theme.textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    Text(row.date),
                    Text(liteTransactionLabel(row.type)),
                    if (row.method != null)
                      Text(
                        row.method == PaymentMethod.cash ? 'Cash' : 'Online',
                      ),
                    if (row.method == null) const Text('Raqam ki entry nahi'),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Rs. ${Money.format(row.amount)}',
                  style: theme.textTheme.titleLarge?.copyWith(color: color),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
