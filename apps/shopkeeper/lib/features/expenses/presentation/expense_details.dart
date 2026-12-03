import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/app_amount_row.dart';
import '../../../core/utils/money.dart';
import '../data/expenses_repository.dart';
import '../models/expense.dart';

void openExpenseDetails(BuildContext context, String id) {
  Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Kharcha Details')),
        body: SafeArea(child: _ExpenseDetails(id: id)),
      ),
    ),
  );
}

class _ExpenseDetails extends ConsumerStatefulWidget {
  const _ExpenseDetails({required this.id});
  final String id;
  @override
  ConsumerState<_ExpenseDetails> createState() => _ExpenseDetailsState();
}

class _ExpenseDetailsState extends ConsumerState<_ExpenseDetails> {
  late final _future = ref.read(expensesRepositoryProvider).history(widget.id);

  String _time(BuildContext context, String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value;
    final pk = date.toUtc().add(const Duration(hours: 5));
    final local = MaterialLocalizations.of(context);
    return '${local.formatMediumDate(pk)} · ${local.formatTimeOfDay(TimeOfDay(hour: pk.hour, minute: pk.minute))}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<ExpenseHistory>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const AppErrorState(message: 'Kharcha load nahi hua.');
        }
        if (!snapshot.hasData) return const AppLoading();
        final h = snapshot.data!;
        final e = h.expense;
        return ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            _card([
              Text(e.name, style: theme.textTheme.titleLarge),
              Text(e.date, style: theme.textTheme.bodySmall),
              if (e.category.isNotEmpty) Text(e.category),
              if (e.cancelled) const Text('Cancel ho gaya'),
              if (!e.cancelled && !e.canEdit)
                Text(
                  'Purana kharcha: edit band hai.',
                  style: theme.textTheme.bodySmall,
                ),
              const Divider(),
              AppAmountRow(
                label: 'Asal kharcha',
                amount: h.edits.firstOrNull?.before ?? e.amount,
              ),
              AppAmountRow(
                label: 'Kul kharcha (ab)',
                amount: e.amount,
                strong: true,
              ),
              AppAmountRow(
                label: 'Ada kiya',
                amount: e.paid,
                color: theme.colorScheme.primary,
              ),
              AppAmountRow(
                label: 'Baqi',
                amount: e.due,
                strong: true,
                color: e.due > 0
                    ? theme.colorScheme.error
                    : theme.colorScheme.primary,
              ),
              if (e.notes.isNotEmpty) Text(e.notes),
            ]),
            const SizedBox(height: AppSpacing.lg),
            Text('Payment history', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            if (h.payments.isEmpty) const Text('Abhi koi payment nahi.'),
            for (final p in h.payments)
              _card([
                AppAmountRow(
                  label: 'Ada kiya',
                  amount: p.amount,
                  strong: true,
                  color: theme.colorScheme.primary,
                ),
                Text(p.account),
                Text('Payment: ${p.date}'),
                Text(
                  'Darj: ${_time(context, p.createdAt)} · ${p.worker}',
                  style: theme.textTheme.bodySmall,
                ),
              ]),
            const SizedBox(height: AppSpacing.lg),
            Text('Update history', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            if (h.edits.isEmpty) const Text('Koi correction nahi hui.'),
            for (final edit in h.edits)
              _card([
                if (edit.before != null && edit.after != null)
                  Text(
                    'Rs. ${Money.format(edit.before!)} → Rs. ${Money.format(edit.after!)}',
                    style: theme.textTheme.titleMedium,
                  ),
                if (edit.oldName != edit.newName)
                  Text('${edit.oldName} → ${edit.newName}'),
                Text(
                  '${_time(context, edit.createdAt)} · ${edit.worker}',
                  style: theme.textTheme.bodySmall,
                ),
              ]),
          ],
        );
      },
    );
  }

  Widget _card(List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.sm),
            children[i],
          ],
        ],
      ),
    ),
  );
}
