import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/activation/data/activation_provider.dart';
import '../../features/subscription/data/license_lifecycle_state.dart';
import '../../features/subscription/data/online_renewal_service.dart';
import '../../features/subscription/data/subscription_access_provider.dart';
import '../../features/subscription/domain/shop_license.dart';
import '../router/app_router.dart';
import '../../core/sync/bill_sync_service.dart';
import '../../core/sync/sync_status_provider.dart';
import '../../features/dashboard/controllers/dashboard_controller.dart';

class RenewalLifecycle extends ConsumerStatefulWidget {
  const RenewalLifecycle({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<RenewalLifecycle> createState() => _RenewalLifecycleState();
}

class _RenewalLifecycleState extends ConsumerState<RenewalLifecycle>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _checking = false;
  bool _renewing = false;
  bool _syncing = false;
  DateTime? _lastSyncAttempt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  void _start() {
    _timer?.cancel();
    unawaited(_check());
    unawaited(_renew());
    unawaited(_sync(force: true));
    _timer = Timer.periodic(const Duration(minutes: 1), (timer) {
      unawaited(_check());
      unawaited(_renew());
      unawaited(_sync());
    });
  }

  Future<void> _sync({bool force = false}) async {
    if (_syncing || !mounted) return;
    final now = DateTime.now();
    if (!force &&
        _lastSyncAttempt != null &&
        now.difference(_lastSyncAttempt!) < const Duration(minutes: 5)) {
      return;
    }
    _syncing = true;
    try {
      final details = await ref.read(activationStorageProvider).read();
      if (!mounted || details == null || !details.welcomeConfirmed) return;
      final access = await ref
          .read(subscriptionAccessProvider)
          .check(shopId: details.shopId, deviceId: details.deviceId);
      if (!mounted ||
          !access.canWrite ||
          access.license?.connectivityMode != ConnectivityMode.onlineOffline) {
        return;
      }
      _lastSyncAttempt = now;
      await ref.read(billSyncServiceProvider).syncPendingBills();
      if (!mounted) return;
      ref.invalidate(dashboardProvider);
      ref.read(appRouterProvider).refresh();
    } catch (_) {
    } finally {
      _syncing = false;
      if (mounted) ref.invalidate(syncStatusProvider);
    }
  }

  Future<void> _check() async {
    if (_checking || !mounted) return;
    _checking = true;
    try {
      final storage = ref.read(activationStorageProvider);
      final access = ref.read(subscriptionAccessProvider);
      final details = await storage.read();
      final LicenseVerification? result = details == null
          ? null
          : await access.check(
              shopId: details.shopId,
              deviceId: details.deviceId,
            );
      if (!mounted) return;
      _publish(result);
    } catch (_) {
      if (mounted) _publish(const LicenseVerification(LicenseStatus.invalid));
    } finally {
      _checking = false;
    }
  }

  void _publish(LicenseVerification? result) {
    final previous = ref.read(licenseLifecycleProvider);
    ref.read(licenseLifecycleProvider.notifier).update(result);
    if (previous?.status != result?.status ||
        previous?.license?.revision != result?.license?.revision) {
      ref.read(appRouterProvider).refresh();
    }
  }

  Future<void> _renew() async {
    if (_renewing || !mounted) return;
    _renewing = true;
    try {
      final renewed = await ref
          .read(onlineRenewalProvider)
          .refresh(automatic: true);
      if (mounted && renewed) await _check();
    } catch (_) {
      // Explicit server denial may have changed persisted access; network failure does not.
      if (mounted) await _check();
    } finally {
      _renewing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
