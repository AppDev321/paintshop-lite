import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_history_dates.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/account.dart';
import 'account_card.dart';

class AccountDailyHistory extends StatefulWidget {
  const AccountDailyHistory({
    super.key,
    required this.dates,
    required this.accounts,
    required this.loadDays,
    required this.loadPeriods,
    required this.onAccount,
    required this.busy,
  });

  final HistoryDates dates;
  final List<Account> accounts;
  final Future<List<String>> Function(
    String start,
    String end, {
    required String before,
  })
  loadDays;
  final Future<Map<String, AccountPeriod>> Function(String start, String end)
  loadPeriods;
  final void Function(Account account, String day) onAccount;
  final bool busy;

  @override
  State<AccountDailyHistory> createState() => _AccountDailyHistoryState();
}

class _AccountDailyHistoryState extends State<AccountDailyHistory> {
  final _days = <String>[];
  final _periods = <String, Map<String, AccountPeriod>>{};
  bool _loading = false;
  bool _more = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _next();
  }

  Future<void> _next() async {
    if (_loading || !_more) return;
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final result = await widget.loadDays(
        widget.dates.start,
        widget.dates.end,
        before: _days.isEmpty ? '' : _days.last,
      );
      final days = result.take(20).toList();
      final values = <String, Map<String, AccountPeriod>>{};
      // Bound local database work to one page; do not load an entire year.
      for (final day in days) {
        values[day] = await widget.loadPeriods(day, day);
        if (!mounted) return;
      }
      if (!mounted) return;
      setState(() {
        _days.addAll(days);
        _periods.addAll(values);
        _more = result.length > 20;
      });
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _account(Account account, AccountPeriod period, String day) =>
      AccountCard(
        account: Account(
          id: account.id,
          name: account.name,
          category: account.category,
          active: account.active,
          balance: period.closing,
        ),
        onTap: widget.busy ? null : () => widget.onAccount(account, day),
      );

  Widget _day(String day, bool first) {
    final theme = Theme.of(context);
    final periods = _periods[day]!;
    final accounts = widget.accounts.where((account) {
      final p = periods[account.id];
      return p != null &&
          (account.active ||
              p.opening != 0 ||
              p.incoming != 0 ||
              p.outgoing != 0 ||
              p.closing != 0);
    }).toList();
    final business = accounts.where((a) => !a.isPersonal).toList();
    final personal = accounts.where((a) => a.isPersonal).toList();
    final total = business.fold<int>(
      0,
      (sum, a) => sum + periods[a.id]!.closing,
    );
    final date = DateTime.tryParse(day);
    final label = date == null
        ? day
        : MaterialLocalizations.of(context).formatFullDate(date);
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ExpansionTile(
        key: PageStorageKey('account-day-$day'),
        initiallyExpanded: first,
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const Icon(Icons.calendar_today_outlined),
        title: Text(label, style: theme.textTheme.titleSmall),
        subtitle: Text(
          'Akhir mein: Rs. ${Money.format(total)}',
          style: TextStyle(
            color: total < 0
                ? theme.colorScheme.error
                : theme.colorScheme.primary,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.md,
        ),
        children: [
          for (final account in business)
            _account(account, periods[account.id]!, day),
          if (personal.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Malik ki personal raqam',
                style: theme.textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final account in personal)
              _account(account, periods[account.id]!, day),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Tareekh ke mutabiq hisaab',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: AppSpacing.sm),
      for (var i = 0; i < _days.length; i++) _day(_days[i], i == 0),
      if (_loading)
        const AppLoading()
      else if (_error)
        AppButton(
          label: 'Dobara koshish karein',
          onPressed: _next,
          style: AppButtonStyle.text,
        )
      else if (_days.isEmpty)
        const AppEmptyState(message: 'Is muddat mein koi entry nahi hai.')
      else if (_more)
        AppButton(
          label: 'Aur tareekhein dekhein',
          onPressed: _next,
          style: AppButtonStyle.text,
        ),
    ],
  );
}
