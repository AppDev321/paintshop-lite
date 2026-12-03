import '../../../core/widgets/app_date_group.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/app_amount_row.dart';
import '../../billing/data/billing_repository.dart';
import '../../billing/models/bill.dart';
import '../../billing/presentation/screens/bill_details_screen.dart';
import '../../billing/presentation/widgets/bill_payment_form.dart';
import '../data/khata_repository.dart';
import '../models/khata.dart';

class KhataScreen extends ConsumerStatefulWidget {
  const KhataScreen({super.key});
  @override
  ConsumerState<KhataScreen> createState() => _KhataScreenState();
}

class _KhataScreenState extends ConsumerState<KhataScreen> {
  bool _painter = false;
  final _search = TextEditingController();
  Timer? _timer;
  late Future<List<KhataPerson>> _future;
  KhataRepository get _repo => ref.read(khataRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _future = _repo.people(false, '');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    final future = _repo.people(_painter, _search.text);
    setState(() {
      _future = future;
    });
  }

  Future<void> _add() async {
    final painter = _painter;
    final input = await showAppBottomSheet<List<String>>(
      context,
      title: painter ? 'Naya Painter' : 'Naya Customer',
      builder: (_) => _PersonForm(painter: painter),
    );
    if (input == null || !mounted) {
      return;
    }
    try {
      await _repo.savePerson(painter, input[0], input[1]);
      if (mounted) {
        _reload();
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, _message(error), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: false,
              icon: Icon(LucideIcons.users),
              label: Text('Customers'),
            ),
            ButtonSegment(
              value: true,
              icon: Icon(LucideIcons.paintbrush),
              label: Text('Painters'),
            ),
          ],
          showSelectedIcon: false,
          selected: {_painter},
          onSelectionChanged: (v) {
            _timer?.cancel();
            _painter = v.first;
            _search.clear();
            _reload();
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Naam ya mobile',
          controller: _search,
          prefixIcon: LucideIcons.search,
          onChanged: (_) {
            _timer?.cancel();
            _timer = Timer(const Duration(milliseconds: 250), () {
              if (mounted) {
                _reload();
              }
            });
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: _painter ? 'Naya Painter' : 'Naya Customer',
          icon: LucideIcons.plus,
          onPressed: _add,
        ),
        const SizedBox(height: AppSpacing.md),
        Expanded(
          child: FutureBuilder<List<KhataPerson>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const AppLoading();
              }
              if (snapshot.hasError) {
                return AppErrorState(
                  message: 'Khata load nahi hua.',
                  onRetry: _reload,
                );
              }
              final people = snapshot.data ?? [];
              if (people.isEmpty) {
                return const AppEmptyState(message: 'Koi record nahi mila.');
              }
              return _PeopleList(
                key: ObjectKey(people),
                initial: people,
                painter: _painter,
                load: (offset) =>
                    _repo.people(_painter, _search.text, offset: offset),
                open: (person) async {
                  await Navigator.of(context, rootNavigator: true).push<void>(
                    MaterialPageRoute(
                      builder: (_) =>
                          _KhataDetails(painter: _painter, person: person),
                    ),
                  );
                  if (mounted) {
                    _reload();
                  }
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

String _message(Object error) => error is StateError
    ? error.message.toString()
    : error is FormatException
    ? error.message
    : 'Record save nahi hua.';

class _PeopleList extends StatefulWidget {
  const _PeopleList({
    super.key,
    required this.initial,
    required this.painter,
    required this.load,
    required this.open,
  });
  final List<KhataPerson> initial;
  final Future<List<KhataPerson>> Function(int) load;
  final ValueChanged<KhataPerson> open;
  final bool painter;
  @override
  State<_PeopleList> createState() => _PeopleListState();
}

class _PeopleListState extends State<_PeopleList> {
  late final _rows = [...widget.initial];
  late bool _more = _rows.length == 40;
  bool _busy = false;
  Future<void> _next() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final rows = await widget.load(_rows.length);
      if (mounted) {
        setState(() {
          _rows.addAll(rows);
          _more = rows.length == 40;
        });
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, _message(error), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    itemCount: _rows.length + (_more ? 1 : 0),
    itemBuilder: (context, index) {
      if (index == _rows.length) {
        return TextButton(
          onPressed: _busy ? null : _next,
          child: const Text('Aur dekhein'),
        );
      }
      final p = _rows[index];
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final dueColor = p.balance > 0 ? colors.error : colors.primary;
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Card(
          margin: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => widget.open(p),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: colors.primaryContainer,
                        child: Icon(
                          widget.painter
                              ? LucideIcons.paintbrush
                              : LucideIcons.userRound,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              style: theme.textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (p.phone.isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.xs),
                              Row(
                                children: [
                                  Icon(
                                    LucideIcons.phone,
                                    size: 14,
                                    color: colors.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Expanded(
                                    child: Text(
                                      p.phone,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  const Divider(),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.painter ? 'Dena hai' : 'Baqi udhaar',
                              style: theme.textTheme.bodySmall,
                            ),
                            Text(
                              'Rs. ${Money.format(p.balance)}',
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: dueColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (p.advance > 0) ...[
                        const SizedBox(width: AppSpacing.sm),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('Advance', style: theme.textTheme.bodySmall),
                            Text(
                              'Rs. ${Money.format(p.advance)}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: colors.primary,
                              ),
                            ),
                          ],
                        ),
                      ] else
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xs,
                          ),
                          decoration: BoxDecoration(
                            color: p.balance > 0
                                ? colors.errorContainer
                                : colors.primaryContainer,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            p.balance > 0
                                ? (widget.painter ? 'Pending' : 'Udhaar')
                                : 'Clear',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: p.balance > 0
                                  ? colors.onErrorContainer
                                  : colors.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _PersonForm extends StatefulWidget {
  const _PersonForm({required this.painter, this.person});
  final bool painter;
  final KhataPerson? person;
  @override
  State<_PersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends State<_PersonForm> {
  late final _name = TextEditingController(text: widget.person?.name);
  late final _phone = TextEditingController(text: widget.person?.phone);
  final _form = GlobalKey<FormState>();
  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppTextField(
          label: 'Naam',
          controller: _name,
          validator: (v) =>
              (v ?? '').trim().isEmpty ? 'Naam zaroori hai.' : null,
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: widget.painter ? 'Mobile (optional)' : 'Mobile',
          controller: _phone,
          keyboardType: TextInputType.phone,
          validator: (v) {
            final phone = (v ?? '').trim().replaceAll(RegExp(r'[\s-]'), '');
            if (widget.painter && phone.isEmpty) {
              return null;
            }
            return RegExp(r'^(03\d{9}|\+923\d{9})$').hasMatch(phone)
                ? null
                : 'Sahi mobile likhein.';
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.pop(context, [_name.text, _phone.text]);
            }
          },
        ),
      ],
    ),
  );
}

class _KhataDetails extends ConsumerStatefulWidget {
  const _KhataDetails({required this.painter, required this.person});
  final bool painter;
  final KhataPerson person;
  @override
  ConsumerState<_KhataDetails> createState() => _KhataDetailsState();
}

class _KhataDetailsState extends ConsumerState<_KhataDetails> {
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

  KhataRepository get _repo => ref.read(khataRepositoryProvider);
  @override
  void initState() {
    super.initState();
    _setDates('Aaj');
    _history = _loadHistory();
  }

  Future<void> _refresh() async {
    final person = (await _repo.people(
      widget.painter,
      '',
      id: _person.id,
    )).single;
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
      builder: (_) => _PersonForm(painter: widget.painter, person: _person),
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
        showAppMessage(context, _message(error), isError: true);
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
        builder: (_) => _NonCashForm(
          opening: opening,
          maximum: _person.balance < _person.advance
              ? _person.balance
              : _person.advance,
        ),
      );
      if (result == null || !mounted) {
        return;
      }
      if (opening) {
        await _repo.opening(
          widget.painter,
          _person.id,
          result.amount,
          advance: result.advance,
        );
      } else {
        await _repo.offset(widget.painter, _person.id, result.amount);
      }
      await _refresh();
    } catch (error) {
      if (mounted) {
        showAppMessage(context, _message(error), isError: true);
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
      final billing = ref.read(billingRepositoryProvider);
      var options = await billing.options();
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
        await billing.openDay(opening.amounts, reason: opening.reason);
        options = await billing.options();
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
        builder: (_) => _MovementForm(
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
        showAppMessage(context, _message(error), isError: true);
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
                  return _History(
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

class _History extends StatefulWidget {
  const _History({
    super.key,
    required this.initial,
    required this.load,
    required this.onBillReturn,
  });
  final Future<void> Function() onBillReturn;
  final List<KhataEntry> initial;
  final Future<List<KhataEntry>> Function(int) load;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  late final _rows = [...widget.initial];
  late bool _more = _rows.length == 50;
  bool _busy = false;
  Future<void> _next() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final rows = await widget.load(_rows.length);
      if (mounted) {
        setState(() {
          _rows.addAll(rows);
          _more = rows.length == 50;
        });
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, _message(error), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => _rows.isEmpty
      ? const AppEmptyState(message: 'Abhi koi transaction nahi.')
      : ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          itemCount: _rows.length + (_more ? 1 : 0),
          itemBuilder: (context, i) {
            if (i == _rows.length) {
              return TextButton(
                onPressed: _busy ? null : _next,
                child: const Text('Aur dekhein'),
              );
            }
            final e = _rows[i];
            final date = DateTime.parse(e.date)
                .toUtc()
                .add(const Duration(hours: 5));
            final theme = Theme.of(context);
            final colors = theme.colorScheme;
            final paid = e.billPaid;
            final due = paid == null ? 0 : e.amount - paid;
            final statusColor = due <= 0
                ? colors.primary
                : (paid ?? 0) > 0
                ? const Color(0xFF92400E)
                : colors.error;
            final statusBackground = due <= 0
                ? colors.primaryContainer
                : (paid ?? 0) > 0
                ? const Color(0xFFFFF4E5)
                : colors.errorContainer;
            return AppDateGroup(
              date: e.date,
              previous: i == 0 ? null : _rows[i - 1].date,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Card(
                  margin: EdgeInsets.zero,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: e.billId == null
                        ? null
                        : () async {
                            await openBillDetails(context, e.billId!);
                            if (mounted) {
                              await widget.onBillReturn();
                            }
                          },
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                paid != null
                                    ? LucideIcons.receiptText
                                    : LucideIcons.wallet,
                                size: 20,
                                color: colors.primary,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  e.label,
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                              if (paid != null) ...[
                                const SizedBox(width: AppSpacing.sm),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.sm,
                                    vertical: AppSpacing.xs,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusBackground,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    due <= 0
                                        ? 'Paid'
                                        : paid > 0
                                        ? 'Partial'
                                        : 'Udhaar',
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(color: statusColor),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            '${MaterialLocalizations.of(context).formatShortDate(date)} · ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
                            style: theme.textTheme.bodySmall,
                          ),
                          const Divider(height: 24),
                          AppAmountRow(
                            label: paid == null ? 'Raqam' : 'Sale total',
                            amount: e.amount,
                            strong: true,
                          ),
                          if (paid != null) ...[
                            AppAmountRow(label: 'Wasool', amount: paid),
                            const SizedBox(height: AppSpacing.sm),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                              ),
                              decoration: BoxDecoration(
                                color: due > 0
                                    ? colors.errorContainer
                                    : colors.primaryContainer,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: AppAmountRow(
                                label: 'Baqi udhaar',
                                amount: due,
                                color: due > 0 ? colors.error : colors.primary,
                                strong: true,
                              ),
                            ),
                          ],
                          if (e.billId != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(
                                  'Sale Details',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: colors.primary,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Icon(
                                  LucideIcons.chevronRight,
                                  size: 18,
                                  color: colors.primary,
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
}

class _MovementForm extends StatefulWidget {
  const _MovementForm({
    required this.accounts,
    required this.advance,
    required this.maximum,
  });
  final List<BillAccount> accounts;
  final bool advance;
  final int maximum;
  @override
  State<_MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends State<_MovementForm> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.advance ? '' : Money.format(widget.maximum),
  );
  final _notes = TextEditingController();
  late String? _account =
      widget.accounts.where((a) => a.defaultCash).firstOrNull?.id ??
      widget.accounts.firstOrNull?.id;
  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppTextField(
          label: 'Raqam',
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            try {
              final n = Money.parse(v ?? '');
              return n <= 0 || (!widget.advance && n > widget.maximum)
                  ? 'Sahi raqam likhein.'
                  : null;
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppSelectionField(
          label: 'Account',
          value: _account,
          options: widget.accounts
              .map((a) => AppSelectionOption(a.id, a.name))
              .toList(),
          onChanged: (v) => setState(() => _account = v),
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(label: 'Note (optional)', controller: _notes),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: _account == null
              ? null
              : () {
                  if (_form.currentState!.validate()) {
                    Navigator.pop(
                      context,
                      KhataMovement(
                        _account!,
                        Money.parse(_amount.text),
                        widget.advance,
                        _notes.text,
                      ),
                    );
                  }
                },
        ),
      ],
    ),
  );
}

class _NonCashForm extends StatefulWidget {
  const _NonCashForm({required this.opening, required this.maximum});
  final bool opening;
  final int maximum;
  @override
  State<_NonCashForm> createState() => _NonCashFormState();
}

class _NonCashFormState extends State<_NonCashForm> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.opening ? '' : Money.format(widget.maximum),
  );
  bool _advance = false;
  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.opening) ...[
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Baqi hisaab')),
              ButtonSegment(value: true, label: Text('Advance')),
            ],
            selected: {_advance},
            onSelectionChanged: (v) => setState(() => _advance = v.first),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        AppTextField(
          label: 'Raqam',
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            try {
              final amount = Money.parse(v ?? '');
              return amount <= 0 || (!widget.opening && amount > widget.maximum)
                  ? 'Sahi raqam likhein.'
                  : null;
            } on FormatException {
              return 'Sahi raqam likhein.';
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.pop(context, (
                amount: Money.parse(_amount.text),
                advance: _advance,
              ));
            }
          },
        ),
      ],
    ),
  );
}
