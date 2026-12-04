import '../../../core/sync/bill_sync_service.dart'
    show syncDataRevisionProvider;
import '../../../core/widgets/app_date_group.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/lite_repository_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/history_day_list.dart';
import '../../../core/widgets/history_day_summary.dart';
import '../../../core/widgets/history_period_card.dart';
import '../../../core/widgets/history_paged_list.dart';
import '../../../core/widgets/history_selected_day.dart';
import '../../billing/models/bill.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../billing/presentation/screens/bill_details_screen.dart';
import '../controllers/returns_controller.dart';
import '../models/return_record.dart';
import 'widgets/return_bill_picker.dart';
import 'widgets/return_form.dart';
import 'widgets/return_history_card.dart';

class ReturnsScreen extends ConsumerStatefulWidget {
  const ReturnsScreen({super.key, this.initialDates});
  final HistoryDates? initialDates;
  @override
  ConsumerState<ReturnsScreen> createState() => _ReturnsScreenState();
}

class _ReturnsScreenState extends ConsumerState<ReturnsScreen> {
  final _search = TextEditingController();
  late HistoryDates _dates = widget.initialDates ?? HistoryDates.period('Aaj');
  Timer? _debounce;
  int _generation = 0;
  Future<HistoryDaySummary>? _consolidated;
  bool _busy = false;
  String _query = '';
  String? _day;

  bool get _grouped =>
      _day == null && (_dates.start.isEmpty || _dates.start != _dates.end);

  Future<List<ReturnRecord>> _load(int offset) => ref
      .read(returnsControllerProvider)
      .list(
        _query,
        offset: offset,
        limit: 41,
        startDate: _day ?? _dates.start,
        endDate: _day ?? _dates.end,
      );

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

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

  String _message(Object e) => e is StateError
      ? e.message.toString()
      : e is FormatException
      ? e.message
      : 'Maal wapsi save nahi hui (${e.runtimeType}).';
  Future<void> _create() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final controller = ref.read(returnsControllerProvider);
      final bill = await showAppBottomSheet<BillSummary>(
        context,
        heightFactor: .90,
        title: 'Original Sale Select Karein',
        builder: (_) => ReturnBillPicker(search: controller.searchBills),
      );
      if (bill == null || !mounted) return;
      final data = await controller.formData(bill.id);
      if (!mounted) return;
      final input = await showAppBottomSheet<LiteReturnInput>(
        context,
        heightFactor: .90,
        title: 'Maal Wapsi',
        builder: (_) => ReturnForm(
          bill: bill,
          items: data.items,
          maximumCredit: data.maximumCredit,
          maximumRefund: data.maximumRefund,
        ),
      );
      if (input == null || !mounted) return;
      await controller.save(input);
      if (mounted) {
        ref.invalidate(dashboardProvider);
        _reload();
      }
    } catch (e) {
      if (mounted) showAppMessage(context, _message(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _print(ReturnRecord record) async {
    try {
      await ref.read(returnsControllerProvider).printReceipt(record);
    } catch (e) {
      if (mounted) {
        showAppMessage(
          context,
          'Receipt print nahi hui (${e.runtimeType}).',
          isError: true,
        );
      }
    }
  }

  Widget _periodHeader() => HistoryPeriodCard(
    future: _consolidated ??= ref
        .read(liteReturnsRepositoryProvider)
        .historyPeriod(
          search: _query,
          startDate: _day ?? _dates.start,
          endDate: _day ?? _dates.end,
        ),
    title: _day != null ? 'Din ka kul hisaab' : '${_dates.label} ka kul hisaab',
    countLabel: 'Kul wapsiyan',
    totalLabel: 'Kul wapsi',
    secondaryLabel: 'Refund diya',
    secondaryColor: AppColors.errorText,
    onRetry: _reload,
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(syncDataRevisionProvider, (_, _) => _reload());
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(
            label: 'Sale se Maal Wapsi',
            icon: LucideIcons.undo2,
            onPressed: _busy ? null : _create,
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: 'Sale no, Wapsi ref no',
            controller: _search,
            prefixIcon: LucideIcons.search,
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 250), () {
                if (mounted) _reload(resetDay: true);
              });
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          AppHistoryDates(
            value: _dates,
            onChanged: (value) {
              _dates = value;
              _reload(resetDay: true);
            },
          ),
          const SizedBox(height: AppSpacing.md),
          if (_day != null)
            HistorySelectedDay(date: _day!, onBack: () => _selectDay(null)),
          Expanded(
            child: _grouped
                ? HistoryDayList(
                    key: ValueKey(_generation),
                    load: (before) => ref
                        .read(liteReturnsRepositoryProvider)
                        .historyDays(
                          search: _query,
                          startDate: _dates.start,
                          endDate: _dates.end,
                          before: before,
                        ),
                    onOpen: _selectDay,
                    totalLabel: 'Kul wapsi',
                    secondaryLabel: 'Refund diya',
                    countLabel: 'wapsi',
                    header: _periodHeader(),
                    secondaryColor: AppColors.errorText,
                  )
                : HistoryPagedList<ReturnRecord>(
                    key: ValueKey(_generation),
                    pageSize: 40,
                    emptyMessage: 'Abhi koi maal wapsi nahi.',
                    header: _periodHeader(),
                    load: _load,
                    itemBuilder: (context, record, previous) => AppDateGroup(
                      date: record.date,
                      previous: previous?.date,
                      child: ReturnHistoryCard(
                        record: record,
                        onOpenBill: record.billId == null
                            ? null
                            : () async {
                                await openBillDetails(context, record.billId!);
                                if (mounted) _reload();
                              },
                        onPrint: _busy ? null : () => _print(record),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
