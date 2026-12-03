import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/app_history_dates.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../reports/controllers/reports_controller.dart';
import '../../reports/models/daily_report.dart';

final dashboardProvider = FutureProvider.autoDispose<DashboardData>((
  ref,
) async {
  final dates = HistoryDates.period('Aaj');
  final now = DateTime.now().toUtc().add(const Duration(hours: 5));
  final midnight = DateTime.utc(now.year, now.month, now.day + 1);
  final timer = Timer(midnight.difference(now), ref.invalidateSelf);
  ref.onDispose(timer.cancel);

  final reports = ref.watch(reportsControllerProvider);
  final setup = ref.watch(shopSetupProvider);
  final details = await setup.details();
  final report = await reports.load(dates.start, dates.end);
  return DashboardData(details.shopName, report);
});

class DashboardData {
  const DashboardData(this.shopName, this.report);
  final String shopName;
  final DailyReport report;
}
