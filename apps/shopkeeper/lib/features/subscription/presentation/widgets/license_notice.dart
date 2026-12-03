import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/license_lifecycle_state.dart';
import '../../domain/shop_license.dart';

class LicenseNotice extends ConsumerWidget {
  const LicenseNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(licenseLifecycleProvider);
    final license = result?.license;
    if (result == null ||
        license == null ||
        GoRouterState.of(context).uri.path == '/settings') {
      return const SizedBox.shrink();
    }
    final now = DateTime.now().toUtc();
    final String message;
    if (result.status == LicenseStatus.expired) {
      final reason = result.reason ?? '';
      message = reason.contains('revoke')
          ? 'Device band hai. Sirf purana record dekh sakte hain.'
          : reason.contains('suspend')
          ? 'Shop suspend hai. Sirf purana record dekh sakte hain.'
          : result.reason ?? 'Subscription expire ho gayi hai. Sirf purana record dekh sakte hain.';
    } else if (result.status == LicenseStatus.gracePeriod) {
      message = 'Grace period chal raha hai. Subscription renew karwa lein.';
    } else if (result.status == LicenseStatus.valid &&
        !license.isLifetime &&
        license.expiresAt.difference(now) <= const Duration(days: 7)) {
      message = 'Subscription 7 din ke andar expire ho jayegi.';
    } else {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).colorScheme;
    final expired = result.status == LicenseStatus.expired;
    return Material(
      color: expired ? colors.errorContainer : colors.tertiaryContainer,
      child: InkWell(
        onTap: () => context.go('/settings'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(expired ? Icons.lock_outline : Icons.info_outline),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
