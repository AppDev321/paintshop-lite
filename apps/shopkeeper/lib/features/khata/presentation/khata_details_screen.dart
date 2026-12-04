import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_history_dates.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../billing/models/lite_payment.dart';
import '../models/khata.dart';
import '../controllers/khata_controller.dart';
import 'khata_error.dart';
import 'widgets/khata_person_form.dart';
import 'widgets/khata_history.dart';
import 'widgets/khata_movement_form.dart';
import 'widgets/khata_totals.dart';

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
  late Future<List<KhataEntry>> _history = _load();
  bool _busy = false;
  KhataController get _repo => ref.read(khataControllerProvider);

  Future<List<KhataEntry>> _load({int offset = 0}) => _repo.history(
    widget.painter,
    _person.id,
    offset: offset,
    startDate: _dates.start,
    endDate: _dates.end,
  );

  Future<void> _refresh() async {
    final person = await _repo.person(widget.painter, _person.id);
    if (mounted) {
      setState(() {
        _person = person;
        _history = _load();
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
  Widget build(BuildContext context) => Scaffold(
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
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_person.phone.isNotEmpty) ...[
                  Text(
                    _person.phone,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: KhataTotals(
                      person: _person,
                      painter: widget.painter,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  label: widget.painter ? 'Payment Karein' : 'Wasooli Karein',
                  icon: LucideIcons.wallet,
                  onPressed: _busy || _person.balance <= 0
                      ? null
                      : () => _move(),
                ),
                if (!widget.painter)
                  TextButton(
                    onPressed: _busy ? null : () => _move(previousDue: true),
                    child: const Text('Purana udhar darj karein'),
                  ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Hisaab ki history',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.sm),
                AppHistoryDates(
                  value: _dates,
                  onChanged: (value) => setState(() {
                    _dates = value;
                    _history = _load();
                  }),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<KhataEntry>>(
              future: _history,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return AppErrorState(
                    message: 'History load nahi hui.',
                    onRetry: () => setState(() => _history = _load()),
                  );
                }
                if (snapshot.connectionState != ConnectionState.done) {
                  return const AppLoading();
                }
                return KhataHistory(
                  key: ObjectKey(snapshot.data),
                  initial: snapshot.data ?? [],
                  onBillReturn: _refresh,
                  load: (offset) => _load(offset: offset),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
