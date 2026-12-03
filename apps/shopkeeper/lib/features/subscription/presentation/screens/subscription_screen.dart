import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../controllers/subscription_controller.dart';
import '../../data/license_lifecycle_state.dart';
import '../../data/online_renewal_service.dart';
import '../../domain/shop_license.dart';

class SubscriptionScreen extends ConsumerStatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  ConsumerState<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends ConsumerState<SubscriptionScreen> {
  late Future<LicenseVerification> _license;
  bool _renewing = false;
  String? _message;

  Future<void> _renew() async {
    if (_renewing) return;
    setState(() {
      _renewing = true;
      _message = null;
    });
    try {
      final renewed = await ref.read(subscriptionControllerProvider).renew();
      if (!mounted) return;
      if (renewed) {
        final result = await _load();
        if (!mounted) return;
        ref.read(licenseLifecycleProvider.notifier).update(result);
        context.go('/startup');
      }
    } on RenewalFailure catch (error) {
      if (mounted) setState(() => _message = error.message);
    } finally {
      if (mounted) {
        setState(() {
          _renewing = false;
          _license = _load();
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _license = _load();
  }

  Future<LicenseVerification> _load() =>
      ref.read(subscriptionControllerProvider).load();

  void _refresh() {
    setState(() => _license = _load());
  }

  String _date(DateTime value) {
    final local = value.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  int _remainingDays(DateTime end) {
    final seconds = end.difference(DateTime.now().toUtc()).inSeconds;
    return seconds <= 0 ? 0 : (seconds / 86400).ceil();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    ref.listen(licenseLifecycleProvider, (previous, next) {
      if (previous?.status != next?.status ||
          previous?.reason != next?.reason ||
          previous?.license?.revision != next?.license?.revision) {
        _refresh();
      }
    });
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: FutureBuilder<LicenseVerification>(
              future: _license,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final result = snapshot.data;
                final license = result?.license;
                final status = result?.status ?? LicenseStatus.invalid;
                final reason = result?.reason ?? '';
                final revoked = reason.contains('revoke');
                final suspended = reason.contains('suspend');
                final adminBlocked =
                    revoked ||
                    suspended ||
                    reason.contains('Admin ne access rok');
                final label = revoked
                    ? 'Device band hai'
                    : suspended
                    ? 'Shop suspend hai'
                    : adminBlocked
                    ? 'Access band hai'
                    : switch (status) {
                        LicenseStatus.valid => 'Active',
                        LicenseStatus.gracePeriod => 'Grace Period',
                        LicenseStatus.expired => 'Expired',
                        LicenseStatus.invalid => 'License verify nahi hua',
                        LicenseStatus.clockRollback =>
                          'Date aur time check karein',
                      };
                final color = switch (status) {
                  LicenseStatus.valid => theme.colorScheme.primary,
                  LicenseStatus.gracePeriod => theme.colorScheme.tertiary,
                  _ => theme.colorScheme.error,
                };
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      result?.canWrite == false
                          ? Icons.lock_outline
                          : Icons.verified_user_outlined,
                      size: 48,
                      color: color,
                    ),
                    const SizedBox(height: 20),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              label,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: color,
                              ),
                            ),
                            if (reason.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(reason, style: theme.textTheme.bodyMedium),
                            ],
                            if (license != null &&
                                (status == LicenseStatus.valid ||
                                    status == LicenseStatus.gracePeriod ||
                                    status == LicenseStatus.expired)) ...[
                              const SizedBox(height: 16),
                              const Divider(),
                              const SizedBox(height: 12),
                              Text(
                                'Subscription ki maloomat',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 12),
                              if (license.isLifetime)
                                const Text('Lifetime — koi expiry nahi')
                              else ...[
                                Text('Expiry: ${_date(license.expiresAt)}'),
                                const SizedBox(height: 8),
                                Text(
                                  'Baqi din: ${_remainingDays(license.expiresAt)}',
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Grace period khatam: ${_date(license.graceEndsAt)}',
                                ),
                              ],
                              if (status == LicenseStatus.gracePeriod) ...[
                                const SizedBox(height: 8),
                                Text(
                                  'Grace period ke baqi din: ${_remainingDays(license.graceEndsAt)}',
                                ),
                              ],
                              const SizedBox(height: 8),
                              Text(
                                license.connectivityMode ==
                                        ConnectivityMode.offlineOnly
                                    ? 'Mode: Offline Only'
                                    : 'Mode: Online + Offline',
                              ),
                              const SizedBox(height: 8),
                              Text('License revision: ${license.revision}'),
                            ],
                            if (status == LicenseStatus.gracePeriod) ...[
                              const SizedBox(height: 16),
                              const Text(
                                'Subscription renew karwa lein. Grace period ke baad naye transactions band honge.',
                              ),
                            ],
                            if (status == LicenseStatus.expired &&
                                !adminBlocked) ...[
                              const SizedBox(height: 16),
                              const Text(
                                'Subscription expire ho gayi hai. Admin se renewal karwayein.',
                              ),
                            ],
                            if (status == LicenseStatus.invalid ||
                                status == LicenseStatus.clockRollback) ...[
                              const SizedBox(height: 16),
                              const Text(
                                'License ya device ki date aur time check karein.',
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: () => context.go('/license-renewal'),
                      icon: const Icon(Icons.upload_file),
                      label: const Text('Offline License Import'),
                    ),
                    const SizedBox(height: 12),
                    if (license != null &&
                        status != LicenseStatus.invalid &&
                        status != LicenseStatus.clockRollback)
                      OutlinedButton.icon(
                        onPressed: _renewing ? null : _renew,
                        icon: const Icon(Icons.sync),
                        label: Text(
                          _renewing
                              ? 'Check ho raha hai...'
                              : adminBlocked
                              ? 'Access Dobara Check Karein'
                              : 'Online License Renew Karein',
                        ),
                      ),
                    if (_message != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _message!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 8),
                    if (!adminBlocked)
                      OutlinedButton(
                        onPressed: _refresh,
                        child: const Text('Dobara Check Karein'),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
