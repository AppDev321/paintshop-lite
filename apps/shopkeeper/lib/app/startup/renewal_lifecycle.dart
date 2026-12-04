import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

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
  final _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _network;
  bool _connected = false;
  bool _foreground = true;
  int _generation = 0;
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
    _foreground = true;
    _network ??= _connectivity.onConnectivityChanged.listen(
      (results) {
        if (!mounted) return;
        _generation++;
        _connectionChanged(results);
      },
      onError: (Object _) {
        if (!mounted) return;
        _generation++;
        _connectionChanged(const [ConnectivityResult.none]);
      },
    );
    unawaited(_check());
    unawaited(_refreshConnection());
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(_check());
      if (_connected) {
        unawaited(_renew());
        unawaited(_sync());
      }
    });
  }

  Future<void> _refreshConnection() async {
    final generation = ++_generation;
    try {
      final results = await _connectivity.checkConnectivity();
      if (mounted && generation == _generation) {
        _connectionChanged(results, force: true);
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        _connectionChanged(const [ConnectivityResult.none]);
      }
    }
  }

  void _connectionChanged(List<ConnectivityResult> results, {bool force = false}) {
    final connected = results.any((result) => result != ConnectivityResult.none);
    final changed = connected != _connected;
    _connected = connected;
    ref.read(syncActivityProvider.notifier).connection(connected);
    if (_foreground && connected && (changed || force)) {
      unawaited(_renew());
      unawaited(_sync(force: true));
    }
  }

  Future<void> _sync({bool force = false}) async {
    if (_syncing || !mounted || !_foreground || !_connected) return;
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
      if (!mounted || !_foreground || !_connected ||
          !access.canWrite ||
          access.license?.connectivityMode != ConnectivityMode.onlineOffline) {
        return;
      }
      _lastSyncAttempt = now;
      ref.read(syncActivityProvider.notifier).syncing(true);
      await ref.read(billSyncServiceProvider).syncPendingBills();
      if (!mounted) return;
      ref.invalidate(dashboardProvider);
      ref.read(appRouterProvider).refresh();
    } catch (_) {
    } finally {
      _syncing = false;
      if (mounted) {
        ref.read(syncActivityProvider.notifier).syncing(false);
        ref.invalidate(syncStatusProvider);
      }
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
    if (_renewing || !mounted || !_foreground || !_connected) return;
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
      _foreground = false;
      _generation++;
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    final network = _network;
    if (network != null) unawaited(network.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
