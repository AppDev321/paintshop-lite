import '../../../../core/widgets/app_date_group.dart';
import '../../../../core/widgets/app_history_dates.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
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
  final _scroll = ScrollController();
  final _search = TextEditingController();
  Timer? _debounce;
  final _bills = <BillSummary>[];
  String _query = '';
  String _status = 'all';
  late HistoryDates _dates;

  int _generation = 0;
  bool _loading = true;
  bool _more = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _dates = widget.initialDates ?? HistoryDates.period('Aaj');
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
            startDate: _dates.start,
            endDate: _dates.end,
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
    appBar: AppBar(
      title: const Text('Sales History'),
      actions: [
        IconButton(
          tooltip: 'Dobara load karein',
          icon: const Icon(LucideIcons.refreshCw),
          onPressed: () => _reload(_query),
        ),
      ],
    ),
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
            AppHistoryDates(
              value: _dates,
              onChanged: (dates) {
                _dates = dates;
                _reload(_query);
              },
            ),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final item in [
                    ('all', 'Sab sales'),
                    ('paid', 'Paid'),
                    ('due', 'Udhaar'),
                    ('cancelled', 'Cancel'),
                  ])
                    ChoiceChip(
                      label: Text(item.$2),
                      selected: _status == item.$1,
                      onSelected: (_) {
                        _status = item.$1;
                        _reload(_query);
                      },
                    ),
                ],
              ),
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
                          child: SaleHistoryCard(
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
