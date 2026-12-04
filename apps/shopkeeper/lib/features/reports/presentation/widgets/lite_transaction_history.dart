import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_date_group.dart';
import '../../../billing/presentation/screens/bill_details_screen.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/lite_report.dart';
import 'transaction_card.dart';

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
        return AppDateGroup(
          date: row.date,
          previous: i == 0 ? null : _rows[i - 1].date,
          child: TransactionCard(
            transaction: row,
            onOpenBill: row.billId == null
                ? null
                : () => openBillDetails(context, row.billId!),
          ),
        );
      },
    );
  }
}
