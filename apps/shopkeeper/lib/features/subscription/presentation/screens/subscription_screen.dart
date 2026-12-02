import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../activation/data/activation_provider.dart';
import '../../data/subscription_access_provider.dart';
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
      final renewed = await ref.read(onlineRenewalProvider).refresh();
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

  Future<LicenseVerification> _load() async {
    final storage = ref.read(activationStorageProvider);
    final access = ref.read(subscriptionAccessProvider);
    final details = await storage.read();
    if (details == null) {
      return const LicenseVerification(
        LicenseStatus.invalid,
        reason: 'Pehle device activate karein.',
      );
    }
    return access.check(shopId: details.shopId, deviceId: details.deviceId);
  }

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
                final label = switch (status) {
                  LicenseStatus.valid => 'Active',
                  LicenseStatus.gracePeriod => 'Grace Period',
                  LicenseStatus.expired => 'Expired',
                  LicenseStatus.invalid => 'License verify nahi hua',
                  LicenseStatus.clockRollback => 'Date aur time check karein',
                };
                final color = switch (status) {
                  LicenseStatus.valid => theme.colorScheme.primary,
                  LicenseStatus.gracePeriod => theme.colorScheme.tertiary,
                  _ => theme.colorScheme.error,
                };
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.verified_user_outlined, size: 48, color: color),
                    const SizedBox(height: 16),
                    Text(
                      'Subscription',
                      style: theme.textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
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
                            if (license != null &&
                                (status == LicenseStatus.valid ||
                                    status == LicenseStatus.gracePeriod ||
                                    status == LicenseStatus.expired)) ...[
                              const SizedBox(height: 16),
                              Text('Expiry: ${_date(license.expiresAt)}'),
                              const SizedBox(height: 8),
                              Text(
                                'Baqi din: ${_remainingDays(license.expiresAt)}',
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Grace period khatam: ${_date(license.graceEndsAt)}',
                              ),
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
                            if (status == LicenseStatus.expired) ...[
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
                    if (license?.connectivityMode !=
                            ConnectivityMode.onlineOffline ||
                        status == LicenseStatus.invalid ||
                        status == LicenseStatus.clockRollback)
                      FilledButton.icon(
                        onPressed: () => context.go('/license-renewal'),
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Offline License Import'),
                      )
                    else
                      FilledButton.icon(
                        onPressed: _renewing ? null : _renew,
                        icon: const Icon(Icons.sync),
                        label: Text(
                          _renewing
                              ? 'Check ho raha hai...'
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
