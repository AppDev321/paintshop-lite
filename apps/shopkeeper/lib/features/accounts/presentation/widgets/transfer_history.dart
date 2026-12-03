import '../../../../core/widgets/app_date_group.dart';

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_history_dates.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/transfer_record.dart';

class TransferHistory extends StatefulWidget {
  const TransferHistory({super.key, required this.load, this.initialDates});

  final HistoryDates? initialDates;

  final Future<List<TransferRecord>> Function(
    int offset,
    String start,
    String end,
  )
  load;

  @override
  State<TransferHistory> createState() => _TransferHistoryState();
}

class _TransferHistoryState extends State<TransferHistory> {
  final _rows = <TransferRecord>[];
  late HistoryDates _dates = widget.initialDates ?? HistoryDates.period('Aaj');
  int _generation = 0;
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
    final generation = _generation;
    try {
      final rows = await widget.load(_rows.length, _dates.start, _dates.end);
      if (mounted && generation == _generation) {
        setState(() {
          _rows.addAll(rows);
          _more = rows.length == 30;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = true;
        });
      }
    } finally {
      if (mounted && generation == _generation) {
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
      AppHistoryDates(
        value: _dates,
        onChanged: (value) {
          setState(() {
            _dates = value;
            _generation++;
            _rows.clear();
            _more = true;
            _loading = false;
            _error = false;
          });
          _next();
        },
      ),
      const SizedBox(height: AppSpacing.md),
      if (_rows.isEmpty && !_loading && !_error)
        const AppEmptyState(
          message: 'Abhi koi transfer nahi hai.',
          icon: Icons.swap_horiz,
        ),
      for (var i = 0; i < _rows.length; i++)
        AppDateGroup(
          date: _rows[i].date,
          previous: i == 0 ? null : _rows[i - 1].date,
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Card(
              child: ListTile(
                title: Text('${_rows[i].fromName} → ${_rows[i].toName}'),
                subtitle: Text(
                  '${_rows[i].date} • Rs. ${Money.format(_rows[i].amount)}'
                  '${_rows[i].cancelled ? ' • Cancelled' : ''}',
                ),
              ),
            ),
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
