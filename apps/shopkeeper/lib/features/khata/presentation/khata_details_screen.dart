import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../billing/presentation/widgets/bill_payment_form.dart';
import '../models/khata.dart';
import '../controllers/khata_controller.dart';
import 'khata_error.dart';
import 'widgets/khata_person_form.dart';
import 'widgets/khata_history.dart';
import 'widgets/khata_movement_form.dart';
import 'widgets/khata_non_cash_form.dart';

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
  late Future<List<KhataEntry>> _history;
  bool _busy = false;
  String _period = 'Aaj';
  String _start = '', _end = '';
  String _date(DateTime value) => value.toIso8601String().substring(0, 10);
  void _setDates(String period) {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    _period = period;
    _end = period == 'Sab'
        ? ''
        : _date(period == 'Kal' ? now.subtract(const Duration(days: 1)) : now);
    _start = switch (period) {
      'Sab' => '',
      'Hafta' => _date(now.subtract(const Duration(days: 6))),
      'Mahina' => _date(DateTime(now.year, now.month)),
      _ => _end,
    };
  }

  Future<List<KhataEntry>> _loadHistory({int offset = 0}) => _repo.history(
    widget.painter,
    _person.id,
    offset: offset,
    startDate: _start,
    endDate: _end,
  );
  Future<void> _customHistory() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (range == null || !mounted) return;
    setState(() {
      _period = 'Custom';
      _start = _date(range.start);
      _end = _date(range.end);
      _history = _loadHistory();
    });
  }

  KhataController get _repo => ref.read(khataControllerProvider);
  @override
  void initState() {
    super.initState();
    _setDates('Aaj');
    _history = _loadHistory();
  }

  Future<void> _refresh() async {
    final person = await _repo.person(widget.painter, _person.id);
    final history = _loadHistory();
    if (mounted) {
      setState(() {
        _person = person;
        _history = history;
      });
    }
  }

  Future<void> _edit() async {
    final input = await showAppBottomSheet<List<String>>(
      context,
      title: 'Record Edit Karein',
      builder: (_) => KhataPersonForm(painter: widget.painter, person: _person),
    );
    if (input == null || !mounted) {
      return;
    }
    try {
      await _repo.savePerson(
        widget.painter,
        input[0],
        input[1],
        id: _person.id,
      );
      await _refresh();
    } catch (error) {
      if (mounted) {
        showAppMessage(context, khataErrorMessage(error), isError: true);
      }
    }
  }

  Future<void> _nonCash({required bool opening}) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await showAppBottomSheet<({int amount, bool advance})>(
        context,
        title: opening ? 'Purana Hisaab' : 'Advance Adjust Karein',
        builder: (_) => KhataNonCashForm(
          opening: opening,
          maximum: _person.balance < _person.advance
              ? _person.balance
              : _person.advance,
        ),
      );
      if (result == null || !mounted) {
        return;
      }
      await _repo.nonCash(
        widget.painter,
        _person.id,
        result.amount,
        opening: opening,
        advance: result.advance,
      );
      await _refresh();
    } catch (error) {
      if (mounted) {
        showAppMessage(context, khataErrorMessage(error), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _move(bool advance) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      var options = await _repo.paymentOptions();
      if (!mounted) {
        return;
      }
      if (options.missingOpenings.isNotEmpty) {
        final opening = await showAppBottomSheet<DailyOpeningInput>(
          context,
          heightFactor: .90,
          title: 'Aaj Ka Opening Balance',
          builder: (_) => DailyOpeningForm(accounts: options.missingOpenings),
        );
        if (opening == null || !mounted) {
          return;
        }
        await _repo.saveOpening(opening.amounts, opening.reason);
        options = await _repo.paymentOptions();
      }
      if (!mounted) {
        return;
      }
      final input = await showAppBottomSheet<KhataMovement>(
        context,
        title: advance
            ? 'Advance'
            : widget.painter
            ? 'Payment'
            : 'Udhaar Wasooli',
        builder: (_) => KhataMovementForm(
          accounts: options.accounts,
          advance: advance,
          maximum: _person.balance,
        ),
      );
      if (input == null || !mounted) {
        return;
      }
      await _repo.move(widget.painter, _person.id, input);
      await _refresh();
    } catch (error) {
      if (mounted) {
        showAppMessage(context, khataErrorMessage(error), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_person.name),
        actions: [
          IconButton(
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
                  if (_person.phone.isNotEmpty) Text(_person.phone),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.painter
                                ? 'Painter ko dena hai'
                                : 'Baqi udhaar',
                          ),
                          Text(
                            'Rs. ${Money.format(_person.balance)}',
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: _person.balance > 0
                                  ? theme.colorScheme.error
                                  : theme.colorScheme.primary,
                            ),
                          ),
                          const Divider(),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Available advance',
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                              Text(
                                'Rs. ${Money.format(_person.advance)}',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_person.balance > 0 && _person.advance > 0)
                    TextButton.icon(
                      onPressed: _busy ? null : () => _nonCash(opening: false),
                      icon: const Icon(LucideIcons.check),
                      label: const Text('Advance adjust karein'),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _busy ? null : () => _nonCash(opening: true),
                      child: const Text('Purana hisaab darj karein'),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: widget.painter ? 'Payment' : 'Wasooli',
                          icon: LucideIcons.wallet,
                          onPressed: _busy || _person.balance <= 0
                              ? null
                              : () => _move(false),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: AppButton(
                          label: 'Advance',
                          style: AppButtonStyle.secondary,
                          onPressed: _busy ? null : () => _move(true),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.history,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text('Hisaab ki history', style: theme.textTheme.titleMedium),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final period in [
                      'Aaj',
                      'Kal',
                      'Hafta',
                      'Mahina',
                      'Sab',
                    ]) ...[
                      ChoiceChip(
                        label: Text(period),
                        selected: _period == period,
                        onSelected: (_) => setState(() {
                          _setDates(period);
                          _history = _loadHistory();
                        }),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    ActionChip(
                      label: const Text('Custom'),
                      onPressed: _customHistory,
                    ),
                  ],
                ),
              ),
            ),
            if (_period == 'Custom') Text('$_start - $_end'),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: FutureBuilder<List<KhataEntry>>(
                future: _history,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const AppLoading();
                  }
                  if (snapshot.hasError) {
                    return AppErrorState(
                      message: 'History load nahi hui.',
                      onRetry: _refresh,
                    );
                  }
                  return KhataHistory(
                    key: ObjectKey(snapshot.data),
                    initial: snapshot.data ?? [],
                    onBillReturn: _refresh,
                    load: (offset) => _loadHistory(offset: offset),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
