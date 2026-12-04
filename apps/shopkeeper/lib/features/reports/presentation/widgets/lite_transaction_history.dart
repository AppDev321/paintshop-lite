import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/shop_date_time.dart';
import '../../../../core/widgets/app_date_group.dart';
import '../../../billing/presentation/screens/bill_details_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
        final kind = moneyIn ? 'Raqam aayi' : moneyOut ? 'Raqam gayi' : liteTransactionLabel(row.type);
        final method = row.method == null ? 'Sirf hisaab' :
            row.method == PaymentMethod.cash ? 'Cash' : 'Online';
        final amount = moneyOut ? -row.amount : row.amount;
        return AppDateGroup(
          date: row.date,
          previous: i == 0 ? null : _rows[i - 1].date,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: row.billId == null ? null : () => openBillDetails(context, row.billId!),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(moneyIn ? LucideIcons.arrowDownLeft : moneyOut ? LucideIcons.arrowUpRight : LucideIcons.receiptText,
                          size: 18, color: color),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: Text(row.description, style: theme.textTheme.titleSmall)),
                        const SizedBox(width: AppSpacing.sm),
                        Flexible(child: Text(
                          'Rs. ${moneyIn && amount > 0 ? '+' : ''}${Money.format(amount)}',
                          textAlign: TextAlign.end,
                          style: theme.textTheme.titleSmall?.copyWith(color: color),
                        )),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text('$kind · $method', style: theme.textTheme.bodySmall),
                    Row(children: [
                      Expanded(child: Text(shopDateTime(row.createdAt, businessDate: row.date),
                        style: theme.textTheme.bodySmall)),
                      if (row.billId != null)
                        Icon(LucideIcons.chevronRight, size: 18, color: theme.colorScheme.primary),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
