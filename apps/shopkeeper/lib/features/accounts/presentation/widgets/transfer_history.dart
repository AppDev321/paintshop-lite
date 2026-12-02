import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/transfer_record.dart';

class TransferHistory extends StatefulWidget {
  const TransferHistory({super.key, required this.load});

  final Future<List<TransferRecord>> Function(int offset) load;

  @override
  State<TransferHistory> createState() => _TransferHistoryState();
}

class _TransferHistoryState extends State<TransferHistory> {
  final _rows = <TransferRecord>[];
  bool _loading = false;
  bool _more = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _next();
  }

  Future<void> _next() async {
    if (_loading || !_more) {
      return;
    }
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final rows = await widget.load(_rows.length);
      if (mounted) {
        setState(() {
          _rows.addAll(rows);
          _more = rows.length == 30;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_rows.isEmpty && !_loading && !_error)
        const AppEmptyState(
          message: 'Abhi koi transfer nahi hai.',
          icon: Icons.swap_horiz,
        ),
      for (final row in _rows)
        Card(
          child: ListTile(
            title: Text('${row.fromName} → ${row.toName}'),
            subtitle: Text(
              '${row.date} • Rs. ${Money.format(row.amount)}'
              '${row.fee > 0 ? ' • Fee: Rs. ${Money.format(row.fee)}' : ''}'
              '${row.cancelled ? ' • Cancelled' : ''}',
            ),
            trailing: row.cancelled
                ? null
                : const Icon(Icons.chevron_right),
            onTap: row.cancelled ? null : () => Navigator.pop(context, row),
          ),
        ),
      if (_loading)
        const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: AppLoading(),
        )
      else if (_error || _more)
        AppButton(
          label: _error ? 'Dobara koshish karein' : 'Aur dekhein',
          icon: Icons.refresh,
          style: AppButtonStyle.text,
          onPressed: _next,
        ),
    ],
  );
}
