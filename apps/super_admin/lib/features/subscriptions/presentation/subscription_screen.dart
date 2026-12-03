import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../shops/controllers/shop_controller.dart';
import '../controllers/subscription_controller.dart';
import '../domain/subscription_summary.dart';
import 'payment_dialog.dart';

class SubscriptionScreen extends ConsumerStatefulWidget {
  const SubscriptionScreen({super.key, this.dashboard = false});
  final bool dashboard;
  @override
  ConsumerState<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends ConsumerState<SubscriptionScreen> {
  String _filter = 'All', _query = '';
  void _refresh() {
    ref.invalidate(shopsProvider);
    ref.invalidate(subscriptionsProvider);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.xl),
    child: ref
        .watch(summaryProvider)
        .when(
          loading: () => const AppLoading(),
          error: (_, _) => AppErrorState(
            message: 'Unable to load subscriptions',
            onRetry: _refresh,
          ),
          data: (rows) {
            final visible = rows
                .where(
                  (r) =>
                      (_filter == 'All' || r.status == _filter) &&
                      ['name', 'owner_name', 'phone'].any(
                        (k) => (r.shop[k] ?? '')
                            .toString()
                            .toLowerCase()
                            .contains(_query),
                      ),
                )
                .toList();
            return ListView(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.dashboard ? 'Dashboard' : 'Subscriptions',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (widget.dashboard)
                  Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.md,
                    children: [
                      _metric('Total shops', rows.length),
                      for (final status in [
                        'Active',
                        'Lifetime',
                        'Expiring soon',
                        'Due today',
                        'Grace period',
                        'Expired',
                        'No subscription',
                        'Suspended',
                      ])
                        _metric(
                          status,
                          rows.where((r) => r.status == status).length,
                        ),
                    ],
                  ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  label: 'Search shop, owner or phone',
                  prefixIcon: Icons.search,
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final s in [
                      'All',
                      'Due today',
                      'Expiring soon',
                      'Grace period',
                      'Expired',
                      'Active',
                      'Lifetime',
                      'No subscription',
                      'Suspended',
                    ])
                      ChoiceChip(
                        label: Text(s),
                        selected: _filter == s,
                        onSelected: (_) => setState(() => _filter = s),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (visible.isEmpty)
                  const AppEmptyState(message: 'No matching shops'),
                for (final r in visible)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.shop['name'].toString(),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          SelectableText(
                            '${r.shop['owner_name']} · ${r.shop['phone']}',
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.lg,
                            runSpacing: AppSpacing.sm,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Chip(label: Text(r.status)),
                              Text(
                                r.isLifetime
                                    ? 'No expiry'
                                    : 'Due: ${billingDate(r.subscription?['expires_at'])}',
                              ),
                              if (r.daysRemaining != null)
                                Text(
                                  r.daysRemaining! < 0
                                      ? '${-r.daysRemaining!} days overdue'
                                      : '${r.daysRemaining} days remaining',
                                ),
                              if (r.subscription != null)
                                Text(
                                  'Last payment: ${rupees(r.subscription?['amount'])}',
                                ),
                              AppButton(
                                label: r.isLifetime
                                    ? 'Change plan'
                                    : 'Renew / change plan',
                                onPressed: () => showDialog<bool>(
                                  context: context,
                                  builder: (_) => PaymentDialog(summary: r),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
  );
  Widget _metric(String label, int value) => SizedBox(
    width: 150,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            Text('$value', style: Theme.of(context).textTheme.headlineSmall),
          ],
        ),
      ),
    ),
  );
}
