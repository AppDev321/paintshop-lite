import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/activation/data/activation_provider.dart';
import '../../features/activation/presentation/screens/activation_screen.dart';
import '../../features/subscription/data/subscription_access_provider.dart';

import '../startup/startup_screen.dart';
import '../../core/sync/bill_sync_service.dart';
import '../../core/sync/sync_status_provider.dart';
import '../../features/subscription/domain/shop_license.dart';
import '../../features/subscription/presentation/screens/subscription_screen.dart';
import '../../features/subscription/presentation/screens/offline_license_import_screen.dart';
import '../../features/activation/data/shop_setup_service.dart';
import '../../features/activation/presentation/screens/initial_shop_setup_screen.dart';

class StartupGuard {
  StartupGuard(this._ref);

  final Ref _ref;

  static const renewalPath = '/license-renewal';
  static const startupPath = '/startup';
  static const restorePath = '/restore-required';
  static const offlineRecoveryPath = '/local-recovery-required';
  static const activationPath = '/activate';
  static const setupPath = '/initial-setup';
  static const restrictedPath = '/license-restricted';

  FutureOr<String?> redirect(BuildContext context, GoRouterState state) {
    if (state.uri.path == startupPath) return null;
    return resolveDestination(context, state);
  }

  Future<String?> resolveDestination(
    BuildContext context,
    GoRouterState state,
  ) async {
    String target;
    try {
      final details = await _ref.read(activationStorageProvider).read();
      if (details == null) {
        target = activationPath;
      } else {
        if (state.uri.path == renewalPath) return null;
        final access = await _ref
            .read(subscriptionAccessProvider)
            .check(shopId: details.shopId, deviceId: details.deviceId);
        if (!access.canWrite && access.status != LicenseStatus.expired) {
          target = restrictedPath;
        } else {
          if (access.canWrite && !details.welcomeConfirmed) {
            return state.uri.path == setupPath ? null : setupPath;
          }
          final setup = await _ref.read(shopSetupProvider).state(details);
          switch (setup) {
            case ShopSetupState.needsSetup:
              target = access.canWrite ? setupPath : restrictedPath;
              break;
            case ShopSetupState.needsRestore:
              target = !access.canWrite
                  ? restrictedPath
                  : access.license?.connectivityMode == ConnectivityMode.offlineOnly
                  ? offlineRecoveryPath
                  : restorePath;
              break;
            case ShopSetupState.ready:
              final entryPaths = [
                startupPath,
                activationPath,
                setupPath,
                restrictedPath,
                restorePath,
                offlineRecoveryPath,
              ];
              return entryPaths.contains(state.uri.path) ? '/' : null;
          }
        }
      }
    } catch (_) {
      target = restrictedPath;
    }
    return state.uri.path == target ? null : target;
  }

  List<RouteBase> get routes => [
    GoRoute(
      path: startupPath,
      builder: (context, state) =>
          _StartupLoader(guard: this, routerState: state),
    ),
    GoRoute(
      path: activationPath,
      builder: (context, state) => ActivationScreen(
        onActivated: (_) {
          if (context.mounted) context.go(setupPath);
        },
      ),
    ),
    GoRoute(
      path: setupPath,
      builder: (context, state) => InitialShopSetupScreen(
        onCompleted: () {
          if (context.mounted) context.go(startupPath);
        },
      ),
    ),
    GoRoute(
      path: renewalPath,
      builder: (context, state) => const OfflineLicenseImportScreen(),
    ),
    GoRoute(
      path: restorePath,
      builder: (context, state) => const _RestoreScreen(),
    ),
    GoRoute(
      path: offlineRecoveryPath,
      builder: (context, state) => const _OfflineRecoveryScreen(),
    ),
    GoRoute(
      path: restrictedPath,
      builder: (context, state) => const Scaffold(body: SubscriptionScreen()),
    ),
  ];
}

class _RestoreScreen extends ConsumerStatefulWidget {
  const _RestoreScreen();

  @override
  ConsumerState<_RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends ConsumerState<_RestoreScreen> {
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    ref.listenManual(syncActivityProvider, (previous, next) {
      if (next.connected && previous?.connected != true) {
        _startRestore();
      }
    });
    _startRestore();
  }

  void _startRestore() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(syncActivityProvider).connected) {
        unawaited(_restore());
      }
    });
  }

  Future<void> _restore() async {
    if (_busy || !ref.read(syncActivityProvider).connected) return;
    setState(() { _busy = true; _message = null; });
    try {
      final details = await ref.read(activationStorageProvider).read();
      if (details == null) throw StateError('Activation required');
      final access = await ref.read(subscriptionAccessProvider).check(
        shopId: details.shopId, deviceId: details.deviceId,
      );
      if (!access.canWrite || access.license?.connectivityMode != ConnectivityMode.onlineOffline) {
        if (mounted) context.go(StartupGuard.startupPath);
        return;
      }
      final setup = ref.read(shopSetupProvider);
      if (await setup.state(details) != ShopSetupState.ready) {
        await ref.read(billSyncServiceProvider).syncPendingBills();
      }
      if (!mounted) return;
      ref.invalidate(syncStatusProvider);
      if (await setup.state(details) == ShopSetupState.ready) {
        if (mounted) context.go(StartupGuard.startupPath);
        return;
      }
      if (mounted) setState(() => _message = 'Restore abhi mukammal nahi hua. Dobara koshish karein.');
    } catch (_) {
      if (mounted) setState(() => _message = 'Data restore nahi ho saka. Internet, license aur shop access check karein.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activity = ref.watch(syncActivityProvider);
    final loading = activity.connected && (_busy || activity.running);
    return _RecoveryLayout(
      icon: loading ? Icons.sync : Icons.cloud_off_outlined,
      title: activity.connected ? 'Shop ka data tayyar ho raha hai' : 'Internet connection chahiye',
      message: !activity.connected
          ? 'Internet aate hi shop ka data khud restore ho jayega.'
          : _message ?? 'Cloud se purana hisaab hasil ho raha hai. Data mukammal hote hi Home khul jayega.',
      action: loading
          ? const CircularProgressIndicator()
          : activity.connected && _message != null
          ? FilledButton(
              onPressed: _restore,
              child: const Text('Dobara koshish karein'),
            )
          : null,
    );
  }
}

class _OfflineRecoveryScreen extends StatelessWidget {
  const _OfflineRecoveryScreen();

  @override
  Widget build(BuildContext context) => const _RecoveryLayout(
    icon: Icons.storage,
    title: 'Purana local data mojood nahi',
    message: 'Yeh shop offline-only hai. Cloud se data restore nahi ho sakta. Purana local backup hasil karne ke liye admin se rabta karein.',
  );
}

class _RecoveryLayout extends StatelessWidget {
  const _RecoveryLayout({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title, message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 44, color: theme.colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(title, style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  Text(message, textAlign: TextAlign.center),
                  if (action != null) ...[
                    const SizedBox(height: 24),
                    action!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StartupLoader extends StatefulWidget {
  const _StartupLoader({required this.guard, required this.routerState});
  final StartupGuard guard;
  final GoRouterState routerState;

  @override
  State<_StartupLoader> createState() => _StartupLoaderState();
}

class _StartupLoaderState extends State<_StartupLoader> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initialize();
    });
  }

  Future<void> _initialize() async {
    final destination = await widget.guard.resolveDestination(
      context,
      widget.routerState,
    );
    if (!mounted) return;
    context.go(destination ?? StartupGuard.restrictedPath);
  }

  @override
  Widget build(BuildContext context) => const StartupScreen();
}
