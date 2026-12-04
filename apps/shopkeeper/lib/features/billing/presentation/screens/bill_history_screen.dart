import '../../../../core/sync/bill_sync_service.dart'
    show syncDataRevisionProvider;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/database/lite_repository_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_date_group.dart';
import '../../../../core/widgets/app_history_dates.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/history_day_list.dart';
import '../../../../core/widgets/history_day_summary.dart';
import '../../../../core/widgets/history_period_card.dart';
import '../../../../core/widgets/history_paged_list.dart';
import '../../../../core/widgets/history_selected_day.dart';
import '../../controllers/billing_controller.dart';
import '../../models/bill.dart';
import '../widgets/sale_history_card.dart';
import 'bill_details_screen.dart';

class BillHistoryScreen extends ConsumerStatefulWidget {
  const BillHistoryScreen({super.key, this.initialDates});
  final HistoryDates? initialDates;

  @override
  ConsumerState<BillHistoryScreen> createState() => _BillHistoryScreenState();
}

class _BillHistoryScreenState extends ConsumerState<BillHistoryScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String _status = 'all';
  String? _day;
  late HistoryDates _dates = widget.initialDates ?? HistoryDates.period('Aaj');
  int _generation = 0;
  Future<HistoryDaySummary>? _consolidated;

  bool get _grouped =>
      _day == null && (_dates.start.isEmpty || _dates.start != _dates.end);

  void _reload({bool resetDay = false}) {
    _debounce?.cancel();
    setState(() {
      _query = _search.text.trim();
      if (resetDay) _day = null;
      _generation++;
      _consolidated = null;
    });
  }

  void _selectDay(String? day) {
    setState(() {
      _day = day;
      _generation++;
      _consolidated = null;
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Widget _periodHeader() => HistoryPeriodCard(
    future: _consolidated ??= ref
        .read(liteBillingRepositoryProvider)
        .historyPeriod(
          search: _query,
          startDate: _day ?? _dates.start,
          endDate: _day ?? _dates.end,
          status: _status,
        ),
    title: _day != null ? 'Din ka kul hisaab' : '${_dates.label} ka kul hisaab',
    countLabel: 'Cancel bills',
    showRecordCount: _status == 'cancelled',
    showBillCount: _status != 'cancelled',
    totalLabel: 'Kul sale',
    secondaryLabel: 'Wasooli',
    secondaryColor: AppColors.successText,
    onRetry: _reload,
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(syncDataRevisionProvider, (_, _) => _reload());
    return Scaffold(
      appBar: AppBar(title: const Text('Sales History')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                label: 'Sale no., naam ya mobile',
                controller: _search,
                prefixIcon: LucideIcons.search,
                onChanged: (_) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 300), () {
                    if (mounted) _reload(resetDay: true);
                  });
                },
                suffix: IconButton(
                  tooltip: 'Search clear karein',
                  icon: const Icon(LucideIcons.x),
                  onPressed: () {
                    _search.clear();
                    _reload(resetDay: true);
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              AppHistoryDates(
                value: _dates,
                onChanged: (dates) {
                  _dates = dates;
                  _reload(resetDay: true);
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final item in [
                      ('all', 'Sab sales'),
                      ('paid', 'Paid'),
                      ('due', 'Udhaar'),
                      ('cancelled', 'Cancel'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.sm),
                        child: ChoiceChip(
                          label: Text(item.$2),
                          selected: _status == item.$1,
                          onSelected: (_) {
                            if (_status == item.$1) return;
                            _status = item.$1;
                            _reload(resetDay: true);
                          },
                        ),
                      ),
                  ],
                ),
              ),
              if (_day != null)
                HistorySelectedDay(date: _day!, onBack: () => _selectDay(null)),
              const SizedBox(height: AppSpacing.sm),
              Expanded(
                child: _grouped
                    ? HistoryDayList(
                        key: ValueKey(_generation),
                        load: (before) => ref
                            .read(liteBillingRepositoryProvider)
                            .historyDays(
                              search: _query,
                              startDate: _dates.start,
                              endDate: _dates.end,
                              status: _status,
                              before: before,
                            ),
                        onOpen: _selectDay,
                        totalLabel: 'Kul sale',
                        secondaryLabel: 'Wasooli',
                        countLabel: 'cancel bills',
                        showRecordCount: _status == 'cancelled',
                        showBillCount: _status != 'cancelled',
                        header: _periodHeader(),
                        secondaryColor: AppColors.successText,
                      )
                    : HistoryPagedList<BillSummary>(
                        key: ValueKey(_generation),
                        pageSize: 30,
                        emptyMessage: 'Koi sale nahi mili.',
                        header: _periodHeader(),
                        load: (offset) => ref
                            .read(billRecordsControllerProvider)
                            .recent(
                              search: _query,
                              offset: offset,
                              limit: 31,
                              startDate: _day ?? _dates.start,
                              endDate: _day ?? _dates.end,
                              status: _status,
                            ),
                        itemBuilder: (context, bill, previous) => AppDateGroup(
                          date: bill.date,
                          previous: previous?.date,
                          child: SaleHistoryCard(
                            bill: bill,
                            onTap: () async {
                              FocusScope.of(context).unfocus();
                              await openBillDetails(context, bill.id);
                              if (mounted) _reload();
                            },
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
