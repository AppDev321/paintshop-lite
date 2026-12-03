import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/activation/data/activation_provider.dart';
import '../../features/activation/presentation/screens/activation_screen.dart';
import '../../features/subscription/data/subscription_access_provider.dart';

import '../startup/startup_screen.dart';
import '../../features/subscription/domain/shop_license.dart';
import '../../features/subscription/presentation/screens/subscription_screen.dart';
import '../../features/subscription/presentation/screens/offline_license_import_screen.dart';
import '../../features/activation/data/shop_setup_service.dart';
import '../../features/activation/presentation/screens/initial_shop_setup_screen.dart';
import '../../features/workers/presentation/screens/worker_selection_screen.dart';

class StartupGuard {
  StartupGuard(this._ref);

  final Ref _ref;

  static const renewalPath = '/license-renewal';
  static const startupPath = '/startup';
  static const workerPath = '/select-worker';
  static const restorePath = '/restore-required';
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
              target = restorePath;
              break;
            case ShopSetupState.needsWorker:
              target = workerPath;
              break;
            case ShopSetupState.ready:
              if (state.uri.path == workerPath) return null;
              final entryPaths = [
                startupPath,
                activationPath,
                setupPath,
                restrictedPath,
                restorePath,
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
      path: workerPath,
      builder: (context, state) => WorkerSelectionScreen(
        onSelected: () {
          if (context.mounted) context.go('/');
        },
      ),
    ),
    GoRoute(
      path: renewalPath,
      builder: (context, state) => const OfflineLicenseImportScreen(),
    ),
    GoRoute(
      path: restorePath,
      builder: (context, state) => const _StartupMessage(
        icon: Icons.sync_problem,
        title: 'Shop data restore karein',
        message: 'Is device ke liye existing shop data restore ya sync karna zaroori hai. Admin se rabta karein.',
        retry: true,
      ),
    ),
    GoRoute(
      path: restrictedPath,
      builder: (context, state) => const Scaffold(body: SubscriptionScreen()),
    ),
  ];
}

class _StartupMessage extends StatelessWidget {
  const _StartupMessage({
    required this.icon,
    required this.title,
    required this.message,
    this.retry = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool retry;

  @override
  Widget build(BuildContext context) {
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
                  Icon(
                    icon,
                    size: 44,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(message, textAlign: TextAlign.center),
                  if (retry) ...[
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: () => context.go(StartupGuard.startupPath),
                      child: const Text('Dobara check karein'),
                    ),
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
