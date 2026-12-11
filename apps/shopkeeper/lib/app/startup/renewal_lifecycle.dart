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
import '../../core/database/database_provider.dart';
import '../../core/sync/sync_status_provider.dart';
import '../../features/backup/data/local_backup_service.dart';

class RenewalLifecycle extends ConsumerStatefulWidget {
  const RenewalLifecycle({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<RenewalLifecycle> createState() => _RenewalLifecycleState();
}

class _RenewalLifecycleState extends ConsumerState<RenewalLifecycle>
    with WidgetsBindingObserver {
  Timer? _timer;
  Timer? _syncTimer;
  final _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _network;
  bool _connected = false;
  bool _foreground = true;
  int _generation = 0;
  bool _checking = false;
  bool _renewing = false;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(licenseLifecycleProvider, (previous, next) {
      if (next?.canWrite == false) _cancelScheduledSync();
    });
    ref.listenManual(syncActivityProvider, (previous, next) {
      if (previous?.running == next.running) return;
      if (next.running) {
        _cancelScheduledSync();
      } else if (_foreground && _connected) {
        _scheduleSync();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  void _start() {
    _timer?.cancel();
    _cancelScheduledSync();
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
        if (_syncTimer == null) unawaited(_sync());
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

  void _connectionChanged(
    List<ConnectivityResult> results, {
    bool force = false,
  }) {
    final connected = results.any(
      (result) => result != ConnectivityResult.none,
    );
    final changed = connected != _connected;
    _connected = connected;
    ref.read(syncActivityProvider.notifier).connection(connected);
    if (!connected) _cancelScheduledSync();
    if (_foreground && connected && (changed || force)) {
      _cancelScheduledSync();
      unawaited(_renew());
      unawaited(_sync());
    }
  }

  void _cancelScheduledSync() {
    _syncTimer?.cancel();
    _syncTimer = null;
    if (mounted) ref.read(nextAutoSyncProvider.notifier).update(null);
  }

  void _scheduleSync() {
    if (!mounted || !_foreground || !_connected ||
        ref.read(licenseLifecycleProvider)?.canWrite == false ||
        ref.read(licenseLifecycleProvider)?.license?.connectivityMode == ConnectivityMode.offlineOnly) return;
    _cancelScheduledSync();
    final next = DateTime.now().add(autoSyncInterval);
    _syncTimer = Timer(autoSyncInterval, () {
      _cancelScheduledSync();
      unawaited(_sync());
    });
    ref.read(nextAutoSyncProvider.notifier).update(next);
  }

  Future<void> _sync() async {
    if (_syncing || !mounted || !_foreground || !_connected ||
        ref.read(syncActivityProvider).running || _syncTimer != null ||
        ref.read(licenseLifecycleProvider)?.canWrite == false ||
        ref.read(licenseLifecycleProvider)?.license?.connectivityMode ==
            ConnectivityMode.offlineOnly) {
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
          !_foreground ||
          !_connected ||
          _syncTimer != null ||
          ref.read(syncActivityProvider).running ||
          !access.canWrite ||
          access.license?.connectivityMode != ConnectivityMode.onlineOffline) {
        return;
      }
      await ref.read(billSyncServiceProvider).syncPendingBills();
      if (!mounted) return;
      ref.read(appRouterProvider).refresh();
    } catch (_) {
    } finally {
      _syncing = false;
      if (mounted) {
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
      final license = result?.license;
      if (details != null && result?.canWrite == true && license != null) {
        try {
          await ref.read(databaseProvider).applyVerifiedShopMode(
            shopId: details.shopId,
            deviceId: details.deviceId,
            authUserId: details.authUserId,
            mode: license.connectivityMode == ConnectivityMode.offlineOnly
                ? 'offline_only' : 'online_offline',
          );
        } catch (_) {}
      }
      if (!mounted) return;
      _publish(result);
      if (_foreground && result?.license?.connectivityMode == ConnectivityMode.offlineOnly) {
        unawaited(_autoBackup());
      }
    } catch (_) {
      if (mounted) _publish(const LicenseVerification(LicenseStatus.invalid));
    } finally {
      _checking = false;
    }
  }

  Future<void> _autoBackup() async {
    if (!mounted || !_foreground) return;
    try {
      final changed = await ref.read(localBackupProvider).autoBackupIfDue();
      if (mounted && changed) ref.invalidate(dailyBackupInfoProvider);
    } catch (_) {}
  }

  void _publish(LicenseVerification? result) {
    final previous = ref.read(licenseLifecycleProvider);
    ref.read(licenseLifecycleProvider.notifier).update(result);
    final oldMode = previous?.license?.connectivityMode;
    final mode = result?.license?.connectivityMode;
    if (result?.canWrite == false || mode == ConnectivityMode.offlineOnly) {
      _cancelScheduledSync();
    }
    if (previous?.status != result?.status || oldMode != mode) {
      ref.read(appRouterProvider).refresh();
    }
    if (mode == ConnectivityMode.onlineOffline &&
        oldMode == ConnectivityMode.offlineOnly && result?.canWrite == true &&
        _foreground && _connected) {
      _cancelScheduledSync();
      unawaited(_sync());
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
      _cancelScheduledSync();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _syncTimer?.cancel();
    final network = _network;
    if (network != null) unawaited(network.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
