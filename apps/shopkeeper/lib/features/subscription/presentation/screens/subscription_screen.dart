import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_button.dart';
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
    if (!mounted) return;
    final license = _load();
    setState(() {
      _license = license;
    });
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
                final (color, surface, icon) = switch (status) {
                  LicenseStatus.valid => (AppColors.successText, AppColors.successSurface, Icons.verified_user_outlined),
                  LicenseStatus.gracePeriod => (AppColors.warningText, AppColors.warningSurface, Icons.access_time),
                  _ => (AppColors.errorText, AppColors.errorSurface, Icons.lock_outline),
                };
                final hasDetails = license != null &&
                    status != LicenseStatus.invalid &&
                    status != LicenseStatus.clockRollback;
                final canRenew = hasDetails;
                final description = reason.isNotEmpty ? reason :
                    switch (status) {
                      LicenseStatus.valid => 'Aap ki subscription active hai.',
                      LicenseStatus.gracePeriod => 'Grace period chal raha hai. Subscription renew karwa lein.',
                      LicenseStatus.expired => 'Subscription expire ho gayi hai. Sirf purana record dekh sakte hain.',
                      _ => 'License ya device ki date aur time check karein.',
                    };
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Subscription', style: theme.textTheme.headlineSmall),
                    const SizedBox(height: AppSpacing.xs),
                    Text('License aur renewal ki maloomat',
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary)),
                    const SizedBox(height: AppSpacing.lg),
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(12)),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(icon, color: color, size: 32),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(label, style: theme.textTheme.titleLarge?.copyWith(color: color)),
                              const SizedBox(height: AppSpacing.xs),
                              Text(description, style: theme.textTheme.bodyMedium?.copyWith(color: color)),
                            ],
                          )),
                        ],
                      ),
                    ),
                    if (hasDetails) ...[
                      const SizedBox(height: AppSpacing.md),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('Subscription ki maloomat', style: theme.textTheme.titleMedium),
                              const SizedBox(height: AppSpacing.md),
                              Container(
                                padding: const EdgeInsets.all(AppSpacing.md),
                                decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(8)),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(license.isLifetime ? 'Plan' :
                                      status == LicenseStatus.gracePeriod ? 'Grace period ke baqi din' : 'Baqi din',
                                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary)),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(license.isLifetime ? 'Lifetime' :
                                      '${_remainingDays(status == LicenseStatus.gracePeriod ? license.graceEndsAt : license.expiresAt)} din',
                                      style: theme.textTheme.headlineMedium?.copyWith(color: color)),
                                    if (license.isLifetime)
                                      const Text('Koi expiry nahi'),
                                  ],
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _detail(context, 'Plan', license.isLifetime ? 'Lifetime' : 'Monthly'),
                              if (!license.isLifetime) ...[
                                _detail(context, 'Expiry', _date(license.expiresAt)),
                                _detail(context, 'Grace period khatam', _date(license.graceEndsAt)),
                              ],
                              _detail(context, 'Mode', license.connectivityMode == ConnectivityMode.offlineOnly
                                ? 'Offline Only' : 'Online + Offline'),
                              _detail(context, 'License revision', '${license.revision}'),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    Text('License renew karein', style: theme.textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.sm),
                    if (canRenew && license.connectivityMode == ConnectivityMode.onlineOffline) ...[
                      AppButton(
                        label: adminBlocked ? 'Access Dobara Check Karein' : 'Online License Renew Karein',
                        icon: Icons.sync,
                        loading: _renewing,
                        fullWidth: true,
                        onPressed: _renewing ? null : _renew,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    AppButton(
                      label: 'Offline License Import',
                      icon: Icons.upload_file,
                      style: license?.connectivityMode == ConnectivityMode.onlineOffline
                          ? AppButtonStyle.secondary : AppButtonStyle.primary,
                      fullWidth: true,
                      onPressed: _renewing ? null : () => context.go('/license-renewal'),
                    ),
                    if (canRenew && license.connectivityMode == ConnectivityMode.offlineOnly) ...[
                      const SizedBox(height: AppSpacing.sm),
                      AppButton(
                        label: adminBlocked ? 'Access Dobara Check Karein' : 'Online License Renew Karein',
                        icon: Icons.sync,
                        style: AppButtonStyle.secondary,
                        fullWidth: true,
                        loading: _renewing,
                        onPressed: _renewing ? null : _renew,
                      ),
                    ],
                    if (_message != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text(_message!, style: TextStyle(color: theme.colorScheme.error)),
                    ],
                    if (!adminBlocked) ...[
                      const SizedBox(height: AppSpacing.sm),
                      AppButton(
                        label: 'Dobara Check Karein',
                        style: AppButtonStyle.text,
                        fullWidth: true,
                        onPressed: _renewing ? null : _refresh,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _detail(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary))),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(value, textAlign: TextAlign.end, style: Theme.of(context).textTheme.titleSmall)),
      ],
    ),
  );
}
