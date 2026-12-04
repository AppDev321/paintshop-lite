import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_date_group.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/presentation/screens/bill_details_screen.dart';
import '../../models/khata.dart';
import '../khata_error.dart';
import 'khata_history_card.dart';

class KhataHistory extends StatefulWidget {
  const KhataHistory({
    super.key,
    required this.initial,
    required this.load,
    required this.onBillReturn,
  });
  final Future<void> Function() onBillReturn;
  final List<KhataEntry> initial;
  final Future<List<KhataEntry>> Function(int) load;
  @override
  State<KhataHistory> createState() => _HistoryState();
}

class _HistoryState extends State<KhataHistory> {
  late final _rows = [...widget.initial];
  late bool _more = _rows.length == 50;
  bool _busy = false;
  Future<void> _next() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final rows = await widget.load(_rows.length);
      if (mounted) {
        setState(() {
          _rows.addAll(rows);
          _more = rows.length == 50;
        });
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, khataErrorMessage(error), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => _rows.isEmpty
      ? const SliverToBoxAdapter(
          child: AppEmptyState(message: 'Abhi koi transaction nahi.'),
        )
      : SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, i) {
              if (i == _rows.length) {
                return TextButton(
                  onPressed: _busy ? null : _next,
                  child: Text(_busy ? 'Load ho raha hai...' : 'Aur dekhein'),
                );
              }
              final entry = _rows[i];
              return AppDateGroup(
                date: entry.date,
                previous: i == 0 ? null : _rows[i - 1].date,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: KhataHistoryCard(
                    entry: entry,
                    onOpenBill: entry.billId == null ? null : () async {
                      await openBillDetails(context, entry.billId!);
                      if (mounted) await widget.onBillReturn();
                    },
                  ),
                ),
              );
            },
            childCount: _rows.length + (_more ? 1 : 0),
          ),
        );
}
