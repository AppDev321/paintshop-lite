import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/admin_ui.dart';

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
    padding: const EdgeInsets.all(AppSpacing.xxl),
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
                      child: AdminPageHeader(
                        widget.dashboard ? 'Dashboard' : 'Subscriptions',
                        widget.dashboard
                            ? 'Overview of your shops and subscription health.'
                            : 'Manage plans, renewals and upcoming due dates.',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),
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
                const SizedBox(height: AppSpacing.xl),
                if (widget.dashboard) ...[
                  Text(
                    'Shop subscriptions',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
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
                        label: Text('$s (${s == 'All' ? rows.length : rows.where((r) => r.status == s).length})'),
                        selected: _filter == s,
                        onSelected: (_) => setState(() => _filter = s),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (visible.isEmpty)
                  const AppEmptyState(message: 'No matching shops'),
                for (final r in visible)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: _SubscriptionCard(summary: r),
                  ),
              ],
            );
          },
        ),
  );
  Widget _metric(String label, int value) => SizedBox(
    width: 184,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AdminStatus(label),
            const SizedBox(height: AppSpacing.md),
            Text('$value', style: Theme.of(context).textTheme.headlineLarge),
          ],
        ),
      ),
    ),
  );
}

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({required this.summary});
  final SubscriptionSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = summary;
    final days = r.daysRemaining;
    final color = switch (r.status) {
      'Expired' || 'Suspended' => AppColors.error,
      'Grace period' || 'Due today' || 'Expiring soon' => const Color(0xFF93610D),
      'Active' || 'Lifetime' => AppColors.primary,
      _ => AppColors.textSecondary,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AdminIconTile(Icons.storefront_outlined),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.shop['name'].toString(), style: theme.textTheme.titleMedium),
                    SelectableText('${r.shop['owner_name']} · ${r.shop['phone']}',
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary)),
                    const SizedBox(height: AppSpacing.sm),
                    AdminStatus(r.status),
                  ],
                )),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              children: [
                _fact(context, 'Plan', r.isLifetime ? 'Lifetime' : r.subscription == null ? 'Not assigned' : 'Monthly'),
                _fact(context, 'Expiry', r.isLifetime ? 'No expiry' : billingDate(r.subscription?['expires_at'])),
                if (days != null)
                  _fact(context, 'Remaining', days < 0 ? '${-days} days overdue' : '$days days', color: color),
                if (r.subscription != null)
                  _fact(context, 'Last payment', rupees(r.subscription?['amount'])),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            const Divider(),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerRight,
              child: AppButton(
                label: r.isLifetime ? 'Change plan' : r.subscription == null ? 'Assign plan' : 'Renew / change plan',
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => PaymentDialog(summary: r),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fact(BuildContext context, String label, String value, {Color? color}) => Container(
    constraints: const BoxConstraints(minWidth: 128),
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(8)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary)),
        const SizedBox(height: AppSpacing.xs),
        Text(value, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color)),
      ],
    ),
  );
}
