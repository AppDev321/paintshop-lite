import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/admin_ui.dart';

import '../../../core/widgets/app_widgets.dart';
import '../../shops/controllers/shop_controller.dart';
import '../../subscriptions/domain/subscription_summary.dart';

class PaymentHistoryScreen extends ConsumerWidget {
  const PaymentHistoryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.all(AppSpacing.xxl),
    child: ref
        .watch(shopsProvider)
        .when(
          loading: () => const AppLoading(),
          error: (_, _) => AppErrorState(
            message: 'Unable to load shops',
            onRetry: () => ref.invalidate(shopsProvider),
          ),
          data: (shops) => ref
              .watch(subscriptionsProvider)
              .when(
                loading: () => const AppLoading(),
                error: (_, _) => AppErrorState(
                  message: 'Unable to load payments',
                  onRetry: () => ref.invalidate(subscriptionsProvider),
                ),
                data: (payments) {
                  final names = {for (final s in shops) s['id']: s['name']};
                  final sorted = [...payments]
                    ..sort(
                      (a, b) => (b['paid_at'] ?? '').toString().compareTo(
                        (a['paid_at'] ?? '').toString(),
                      ),
                    );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: const AdminPageHeader(
                              'Payments',
                              'Review subscription payments and transaction history.',
                            ),
                          ),
                          IconButton(
                            tooltip: 'Refresh',
                            onPressed: () =>
                                ref.invalidate(subscriptionsProvider),
                            icon: const Icon(Icons.refresh),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Expanded(
                        child: sorted.isEmpty
                            ? const AppEmptyState(message: 'No payment history')
                            : ListView.builder(
                                itemCount: sorted.length,
                                itemBuilder: (_, i) {
                                  final p = sorted[i];
                                  return Card(
                                    child: ListTile(
                                      leading: const AdminIconTile(
                                        Icons.payments_outlined,
                                      ),
                                      title: Text(
                                        names[p['shop_id']]?.toString() ??
                                            'Unknown shop',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                      subtitle: Text(
                                        'Paid: ${billingDate(p['paid_at'])} · ${p['payment_method'] ?? 'Unknown method'}\nPlan: ${p['plan_type'] == 'lifetime' ? 'Lifetime' : 'Monthly'} · Reference: ${p['payment_reference'] ?? '—'}',
                                      ),
                                      trailing: Text(
                                        rupees(p['amount']),
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                            ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  );
                },
              ),
        ),
  );
}
