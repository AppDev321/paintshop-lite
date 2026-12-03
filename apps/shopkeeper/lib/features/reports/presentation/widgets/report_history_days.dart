import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/daily_report.dart';
import '../../controllers/reports_controller.dart';

class ReportHistoryDays extends ConsumerStatefulWidget {
  const ReportHistoryDays({
    super.key,
    required this.start,
    required this.end,
    required this.onDetails,
  });
  final String start, end;
  final void Function(DailyReport) onDetails;
  @override
  ConsumerState<ReportHistoryDays> createState() => _ReportHistoryDaysState();
}

class _ReportHistoryDaysState extends ConsumerState<ReportHistoryDays> {
  final _reports = <DailyReport>[];
  bool _busy = false, _more = true, _error = false;

  @override
  void initState() {
    super.initState();
    _next();
  }

  Future<void> _next() async {
    if (_busy || !_more) return;
    setState(() {
      _busy = true;
      _error = false;
    });
    try {
      final repo = ref.read(reportsControllerProvider);
      final days = await repo.historyDays(
        widget.start,
        widget.end,
        before: _reports.isEmpty ? '' : _reports.last.startDate,
      );
      final page = <DailyReport>[];
      for (final day in days.take(20)) {
        page.add(await repo.load(day, day));
        if (!mounted) return;
      }
      if (!mounted) return;
      setState(() {
        _reports.addAll(page);
        _more = days.length > 20;
      });
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Tareekh ke mutabiq hisaab',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: AppSpacing.sm),
      for (final report in _reports)
        Card(
          child: ListTile(
            leading: const Icon(LucideIcons.calendarDays),
            title: Text(report.startDate),
            subtitle: Text(
              'Akhir mein: Rs. ${Money.format(report.businessBalance)}',
            ),
            trailing: const Icon(LucideIcons.chevronRight),
            onTap: () => widget.onDetails(report),
          ),
        ),
      if (_busy)
        const AppLoading()
      else if (_error)
        TextButton(onPressed: _next, child: const Text('Dobara koshish karein'))
      else if (_reports.isEmpty)
        const AppEmptyState(message: 'Is muddat mein koi hisaab nahi.')
      else if (_more)
        TextButton(
          onPressed: _next,
          child: const Text('Aur tareekhein dekhein'),
        ),
    ],
  );
}
