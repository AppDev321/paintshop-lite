import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../utils/shop_date_time.dart';
import 'app_widgets.dart';
import 'finance_metrics.dart';
import 'history_day_summary.dart';

class HistoryDayList extends StatefulWidget {
  const HistoryDayList({
    super.key,
    required this.load,
    required this.onOpen,
    required this.totalLabel,
    required this.secondaryLabel,
    required this.countLabel,
    this.header,
    this.extraLabel,
    this.showRecordCount = true,
    this.showBillCount = true,
    this.totalColor,
    this.secondaryColor,
  });

  final Future<List<HistoryDaySummary>> Function(String?) load;
  final ValueChanged<String> onOpen;
  final String totalLabel, secondaryLabel, countLabel;
  final Color? totalColor, secondaryColor;
  final String? extraLabel;
  final bool showRecordCount, showBillCount;
  final Widget? header;

  @override
  State<HistoryDayList> createState() => _HistoryDayListState();
}

class _HistoryDayListState extends State<HistoryDayList> {
  late Future<List<HistoryDaySummary>> _future = widget.load(null);
  final _cursors = <String?>[null];
  int _page = 0;

  void _go(int page, {String? before}) {
    if (page < 0) return;
    setState(() {
      if (page == _cursors.length) {
        _cursors.add(before);
      } else if (before != null) {
        _cursors[page] = before;
        _cursors.removeRange(page + 1, _cursors.length);
      }
      _page = page;
      _future = widget.load(_cursors[page]);
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<HistoryDaySummary>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const AppLoading();
      }
      if (snapshot.hasError) {
        return AppErrorState(message: 'Hisaab load nahi hua.',
          onRetry: () => _go(_page));
      }
      final fetched = snapshot.data ?? const <HistoryDaySummary>[];
      final more = fetched.length > 30;
      final rows = fetched.take(30).toList(growable: false);
      final headerCount = widget.header == null ? 0 : 1;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView.separated(
              key: ValueKey(_page),
              itemCount: headerCount + 1 + (rows.isEmpty ? 1 : rows.length),
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, index) {
                if (headerCount == 1 && index == 0) return widget.header!;
                if (index == headerCount) {
                  return Text('Din select karein', style: Theme.of(context).textTheme.labelLarge);
                }
                if (rows.isEmpty) return const AppEmptyState(message: 'Koi record nahi mila.');
                final day = rows[index - headerCount - 1];
                return Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => widget.onOpen(day.date),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(shopDateTime(day.date),
                                style: Theme.of(context).textTheme.titleSmall)),
                              if (widget.showRecordCount)
                                Text('${day.count} ${widget.countLabel}',
                                style: Theme.of(context).textTheme.bodySmall),
                              const SizedBox(width: AppSpacing.xs),
                              const Icon(LucideIcons.chevronRight, size: 18),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          ReportMetrics(items: [
                            if (widget.showBillCount && day.billCount != null)
                              ReportMetric('Kul bills', day.billCount!, isCount: true),
                            if (day.sales != null)
                              ReportMetric('Kul sale', day.sales!),
                            ReportMetric(widget.totalLabel, day.total, color: widget.totalColor),
                            if (day.secondary != null)
                              ReportMetric(widget.secondaryLabel, day.secondary!,
                                color: widget.secondaryColor),
                            if (widget.extraLabel != null && day.extraAmount != null)
                              ReportMetric(widget.extraLabel!, day.extraAmount!),
                          ]),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (_page > 0 || more)
            Row(
              children: [
                Expanded(child: TextButton(
                  onPressed: _page == 0 ? null : () => _go(_page - 1),
                  child: const Text('Naye din'),
                )),
                Text('${_page + 1}'),
                Expanded(child: TextButton(
                  onPressed: !more ? null
                      : () => _go(_page + 1, before: rows.last.date),
                  child: const Text('Purane din'),
                )),
              ],
            ),
        ],
      );
    },
  );
}
