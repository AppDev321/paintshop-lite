import '../../../../core/widgets/app_date_group.dart';
import '../../../../core/widgets/app_history_dates.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/billing_controller.dart';
import '../../models/bill.dart';
import '../widgets/bill_status_chip.dart';
import 'bill_details_screen.dart';

class BillHistoryScreen extends ConsumerStatefulWidget {
  const BillHistoryScreen({super.key, this.initialDates});
  final HistoryDates? initialDates;

  @override
  ConsumerState<BillHistoryScreen> createState() => _BillHistoryScreenState();
}

class _BillHistoryScreenState extends ConsumerState<BillHistoryScreen> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  Timer? _debounce;
  final _bills = <BillSummary>[];
  String _query = '';
  String _status = 'all';
  String _period = 'Aaj';
  String _start = '', _end = '';

  String _date(DateTime d) => d.toIso8601String().substring(0, 10);
  void _setDates(String period) {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    _period = period;
    _end = period == 'Sab'
        ? ''
        : _date(period == 'Kal' ? now.subtract(const Duration(days: 1)) : now);
    _start = switch (period) {
      'Sab' => '',
      'Hafta' => _date(now.subtract(Duration(days: now.weekday - 1))),
      'Saal' => _date(DateTime(now.year)),
      'Mahina' => _date(DateTime(now.year, now.month)),
      _ => _end,
    };
  }

  Future<void> _custom() async {
    final today = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: today,
    );
    if (range == null || !mounted) return;
    _period = 'Custom';
    _start = _date(range.start);
    _end = _date(range.end);
    _reload(_query);
  }

  int _generation = 0;
  bool _loading = true;
  bool _more = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    final dates = widget.initialDates;
    if (dates == null) {
      _setDates('Aaj');
    } else {
      _period = dates.label;
      _start = dates.start;
      _end = dates.end;
    }
    _reload('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 200 && !_loading && _more && !_error) {
      _load();
    }
  }

  void _reload(String query) {
    _generation++;
    setState(() {
      _query = query;
      _bills.clear();
      _more = true;
      _loading = false;
      _error = false;
    });
    _load();
  }

  void _changed(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        _reload(value.trim());
      }
    });
  }

  Future<void> _load() async {
    if (_loading || !_more) {
      return;
    }
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final rows = await ref
          .read(billRecordsControllerProvider)
          .recent(
            search: _query,
            offset: _bills.length,
            startDate: _start,
            endDate: _end,
            status: _status,
          );
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _bills.addAll(rows);
        _more = rows.length == 30;
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = true);
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sales History')),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          children: [
            AppTextField(
              label: 'Sale no., naam ya mobile',
              controller: _search,
              prefixIcon: LucideIcons.search,
              onChanged: _changed,
              suffix: IconButton(
                tooltip: 'Search clear karein',
                icon: const Icon(LucideIcons.x),
                onPressed: () {
                  _debounce?.cancel();
                  _search.clear();
                  _reload('');
                },
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final period in [
                    'Aaj',
                    'Kal',
                    'Hafta',
                    'Mahina',
                    'Saal',
                    'Sab',
                  ]) ...[
                    ChoiceChip(
                      label: Text(period),
                      selected: _period == period,
                      onSelected: (_) {
                        _setDates(period);
                        _reload(_query);
                      },
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  ActionChip(label: const Text('Custom'), onPressed: _custom),
                ],
              ),
            ),
            if (_period == 'Custom') Text('$_start - $_end'),
            Row(
              children: [
                for (final item in [
                  ('all', 'Sab sales'),
                  ('paid', 'Paid'),
                  ('due', 'Udhaar'),
                ]) ...[
                  ChoiceChip(
                    label: Text(item.$2),
                    selected: _status == item.$1,
                    onSelected: (_) {
                      _status = item.$1;
                      _reload(_query);
                    },
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: _bills.isEmpty && _loading
                  ? const AppLoading()
                  : _bills.isEmpty && _error
                  ? AppErrorState(
                      message: 'Sales load nahi huin.',
                      onRetry: _load,
                    )
                  : _bills.isEmpty
                  ? const AppEmptyState(message: 'Koi sale nahi mili.')
                  : ListView.separated(
                      controller: _scroll,
                      itemCount: _bills.length + (_more ? 1 : 0),
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.sm),
                      itemBuilder: (context, index) {
                        if (index == _bills.length) {
                          return _loading
                              ? const Center(child: CircularProgressIndicator())
                              : TextButton(
                                  onPressed: _load,
                                  child: Text(
                                    _error
                                        ? 'Dobara koshish karein'
                                        : 'Aur sales',
                                  ),
                                );
                        }
                        final bill = _bills[index];
                        return AppDateGroup(
                          date: bill.date,
                          previous: index == 0 ? null : _bills[index - 1].date,
                          child: _HistoryCard(
                            bill: bill,
                            onTap: () async {
                              FocusScope.of(context).unfocus();
                              await openBillDetails(context, bill.id);
                              if (mounted) {
                                _reload(_query);
                              }
                            },
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.bill, required this.onTap});

  final BillSummary bill;
  final VoidCallback onTap;

  Widget _metadata(BuildContext context, IconData icon, String value) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.receiptText,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(bill.number, style: theme.textTheme.titleSmall),
                  ),
                  BillStatusChip(bill: bill),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              _metadata(context, LucideIcons.history, billDateTime(bill)),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              LucideIcons.userRound,
                              size: 17,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Text(
                                bill.customer.isEmpty
                                    ? 'Cash customer'
                                    : bill.customer,
                                style: theme.textTheme.titleMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        if (bill.customerPhone.trim().isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xs),
                          _metadata(
                            context,
                            LucideIcons.phone,
                            bill.customerPhone,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Rs. ${Money.format(bill.total)}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
              if (bill.due > 0) ...[
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: colors.error.withValues(alpha: .07),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.wallet, size: 16, color: colors.error),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Baqi udhaar',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.error,
                          ),
                        ),
                      ),
                      Text(
                        'Rs. ${Money.format(bill.due)}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: colors.error,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
