import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/lite_repository_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/shop_date_time.dart';
import '../../../core/widgets/app_widgets.dart';
import '../models/lite_report.dart';
import 'transaction_day_screen.dart';
import 'widgets/lite_report_summary.dart';

class ReportRangeDetailsScreen extends ConsumerStatefulWidget {
  const ReportRangeDetailsScreen({
    super.key,
    required this.start,
    required this.end,
  });

  final String start, end;

  @override
  ConsumerState<ReportRangeDetailsScreen> createState() =>
      _ReportRangeDetailsScreenState();
}

class _ReportRangeDetailsScreenState
    extends ConsumerState<ReportRangeDetailsScreen> {
  late Future<LiteReport> _report = _load();

  Future<LiteReport> _load() => ref.read(liteReportsRepositoryProvider)
      .summary(widget.start, widget.end);

  @override
  Widget build(BuildContext context) {
    final singleDay = widget.start == widget.end;
    final dateLabel = singleDay
        ? shopDateTime(widget.start)
        : '${shopDateTime(widget.start)} se ${shopDateTime(widget.end)}';
    return Scaffold(
      appBar: AppBar(title: Text(singleDay ? 'Din ki report' : 'Mukammal report')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: FutureBuilder<LiteReport>(
            future: _report,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const AppLoading();
              }
              if (snapshot.hasError || !snapshot.hasData) {
                return AppErrorState(
                  message: 'Report load nahi hui.',
                  onRetry: () => setState(() => _report = _load()),
                );
              }
              return ListView(
                children: [
                  Text(dateLabel, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: AppSpacing.sm),
                  LiteReportSummary(report: snapshot.data!),
                  if (singleDay)
                    OutlinedButton(
                      onPressed: () async {
                        await Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => TransactionDayScreen(day: widget.start),
                          ),
                        );
                        if (mounted) setState(() => _report = _load());
                      },
                      child: const Text('Din ka len den dekhein'),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
