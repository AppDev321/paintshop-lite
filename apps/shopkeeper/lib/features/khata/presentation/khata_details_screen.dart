import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/lite_repository_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/history_day_summary.dart';
import '../../../core/widgets/history_day_list.dart';
import '../../../core/widgets/history_period_card.dart';
import '../../../core/widgets/history_selected_day.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../billing/models/lite_payment.dart';
import '../../subscription/data/license_lifecycle_state.dart';
import '../models/khata.dart';
import '../controllers/khata_controller.dart';
import 'khata_error.dart';
import 'widgets/khata_person_form.dart';
import 'widgets/khata_history.dart';
import 'widgets/khata_movement_form.dart';
import 'widgets/khata_person_header.dart';

class KhataDetailsScreen extends ConsumerStatefulWidget {
  const KhataDetailsScreen({
    super.key,
    required this.painter,
    required this.person,
  });
  final bool painter;
  final KhataPerson person;

  @override
  ConsumerState<KhataDetailsScreen> createState() => _KhataDetailsState();
}

class _KhataDetailsState extends ConsumerState<KhataDetailsScreen> {
  late KhataPerson _person = widget.person;
  HistoryDates _dates = HistoryDates.period('Aaj');
  String? _day;
  int _generation = 0;
  Future<HistoryDaySummary>? _period;
  bool get _grouped => _day == null && (_dates.start.isEmpty || _dates.start != _dates.end);
  bool _busy = false;
  KhataController get _repo => ref.read(khataControllerProvider);

  Future<List<KhataEntry>> _load(int offset) => _repo.history(
    widget.painter,
    _person.id,
    offset: offset,
    limit: 51,
    startDate: _day ?? _dates.start,
    endDate: _day ?? _dates.end,
  );

  Future<void> _refresh() async {
    final person = await _repo.person(widget.painter, _person.id);
    if (mounted) {
      setState(() {
        _person = person;
        _generation++;
        _period = null;
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showAppMessage(context, khataErrorMessage(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit() => _run(() async {
    final input = await showAppBottomSheet<List<String>>(
      context,
      title: 'Record Edit Karein',
      builder: (_) => KhataPersonForm(painter: widget.painter, person: _person),
    );
    if (input == null || !mounted) return;
    await _repo.savePerson(widget.painter, input[0], input[1], id: _person.id);
    await _refresh();
  });

  Future<void> _move({bool previousDue = false}) => _run(() async {
    final input = await showAppBottomSheet<KhataFormValue>(
      context,
      title: previousDue
          ? 'Purana Udhar'
          : widget.painter
          ? 'Payment Karein'
          : 'Udhar Wasooli',
      builder: (_) => KhataMovementForm(
        previousDue: previousDue,
        maximum: previousDue ? null : _person.balance,
        currentBalance: _person.balance,
        personName: _person.name,
        painter: widget.painter,
      ),
    );
    if (input == null || !mounted) return;
    if (previousDue) {
      await _repo.addPreviousDue(_person.id, input.amount, notes: input.notes);
    } else {
      await _repo.move(
        widget.painter,
        _person.id,
        LitePayment(input.method, input.amount),
        notes: input.notes,
      );
    }
    await _refresh();
  });

  @override
  Widget build(BuildContext context) {
    final blocked = ref.watch(licenseLifecycleProvider.select((value) => value?.canWrite == false));
    return Scaffold(
    appBar: AppBar(
      title: Text(_person.name),
      actions: [
        IconButton(
          tooltip: 'Record edit karein',
          icon: const Icon(LucideIcons.pencil),
          onPressed: _busy ? null : _edit,
        ),
      ],
    ),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppHistoryDates(
              value: _dates,
              onChanged: (value) => setState(() {
                _dates = value;
                _day = null;
                _generation++;
                _period = null;
              }),
            ),
            if (_day != null)
              HistorySelectedDay(date: _day!, onBack: () => _selectDay(null)),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: _grouped
                  ? HistoryDayList(
                      key: ValueKey(_generation),
                      load: (before) => ref.read(liteKhataRepositoryProvider)
                          .historyDays(widget.painter, _person.id,
                            startDate: _dates.start, endDate: _dates.end, before: before),
                      onOpen: _selectDay,
                      header: _header(blocked),
                      totalLabel: widget.painter ? 'Commission bani' : 'Bills ka udhar',
                      secondaryLabel: widget.painter ? 'Ada kiya' : 'Udhar ki wasooli',
                      countLabel: 'entries',
                      secondaryColor: widget.painter ? AppColors.errorText : AppColors.successText,
                    )
                  : KhataHistory(
                      key: ValueKey(_generation),
                      header: _header(blocked),
                      onBillReturn: _refresh,
                      load: _load,
                    ),
            ),
          ],
        ),
      ),
    ),
    );
  }

  void _selectDay(String? day) => setState(() {
    _day = day;
    _generation++;
    _period = null;
  });

  Widget _header(bool blocked) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      KhataPersonHeader(
        person: _person,
        painter: widget.painter,
        busy: _busy,
        onPayment: blocked ? null : () => _move(),
        onPreviousDue: () => _move(previousDue: true),
      ),
      const SizedBox(height: AppSpacing.sm),
      HistoryPeriodCard(
        future: _period ??= ref.read(liteKhataRepositoryProvider).historyPeriod(
          widget.painter, _person.id,
          startDate: _day ?? _dates.start,
          endDate: _day ?? _dates.end,
        ),
        title: _day == null ? '${_dates.label} ka kul hisaab' : 'Din ka kul hisaab',
        countLabel: 'Kul entries',
        totalLabel: widget.painter ? 'Commission bani' : 'Bills ka udhar',
        secondaryLabel: widget.painter ? 'Ada kiya' : 'Udhar ki wasooli',
        secondaryColor: widget.painter ? AppColors.errorText : AppColors.successText,
        onRetry: () => setState(() {
          _period = null;
          _generation++;
        }),
      ),
    ],
  );
}
