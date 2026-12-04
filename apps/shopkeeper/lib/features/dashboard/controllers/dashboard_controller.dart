import '../../../core/sync/bill_sync_service.dart'
    show syncDataRevisionProvider;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/app_history_dates.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../../core/database/lite_repository_providers.dart';
import '../../reports/models/lite_report.dart';

final dashboardProvider = FutureProvider.autoDispose<DashboardData>((
  ref,
) async {
  ref.watch(syncDataRevisionProvider);
  final dates = HistoryDates.period('Aaj');
  final now = DateTime.now().toUtc().add(const Duration(hours: 5));
  final midnight = DateTime.utc(now.year, now.month, now.day + 1);
  final timer = Timer(midnight.difference(now), ref.invalidateSelf);
  ref.onDispose(timer.cancel);

  final reports = ref.watch(liteReportsRepositoryProvider);
  final setup = ref.watch(shopSetupProvider);
  final details = await setup.details();
  final report = await reports.summary(dates.start, dates.end);
  return DashboardData(details.shopName, dates.start, report);
});

class DashboardData {
  const DashboardData(this.shopName, this.date, this.report);
  final String shopName, date;
  final LiteReport report;
}
