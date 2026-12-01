import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/activation/data/activation_provider.dart';
import '../../features/activation/presentation/screens/activation_screen.dart';
import '../../features/subscription/data/subscription_access_provider.dart';
import '../../features/subscription/domain/shop_license.dart';
import '../startup/startup_screen.dart';


class StartupGuard {
  StartupGuard(this._ref);

  final Ref _ref;

  static const activationPath = '/activate';
  static const setupPath = '/initial-setup';
  static const restrictedPath = '/license-restricted';
  static const startupPath = '/startup';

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
        final access = await _ref
            .read(subscriptionAccessProvider)
            .check(shopId: details.shopId, deviceId: details.deviceId);
        target = switch (access.status) {
          LicenseStatus.valid || LicenseStatus.gracePeriod => setupPath,
          LicenseStatus.expired ||
          LicenseStatus.invalid ||
          LicenseStatus.clockRollback => restrictedPath,
        };
      }
    } catch (_) {
      target = restrictedPath;
    }
    return state.uri.path == target ? null : target;
  }

  Future<String?> redirect(
      BuildContext context,
      GoRouterState state,
      ) async {
    if (state.uri.path == startupPath) {
      return null;
    }

    return resolveDestination(context, state);
  }

  List<RouteBase> get routes => [
    GoRoute(
      path: startupPath,
      builder: (context, state) => _StartupLoader(
        guard: this,
        routerState: state,
      ),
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
      builder: (context, state) => const _StartupMessage(
        icon: Icons.check_circle_outline,
        title: 'Device activate ho gayi',
        message: 'Shop setup aglay marhalay mein mukammal hoga.',
      ),
    ),
    GoRoute(
      path: restrictedPath,
      builder: (context, state) => const _StartupMessage(
        icon: Icons.lock_outline,
        title: 'License check karein',
        message: 'License, device storage ya date aur time check karein. Zaroorat par admin se rabta karein.',
        retry: true,
      ),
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
                      onPressed: () => context.go('/'),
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
  const _StartupLoader({
    required this.guard,
    required this.routerState,
  });

  final StartupGuard guard;
  final GoRouterState routerState;

  @override
  State<_StartupLoader> createState() =>
      _StartupLoaderState();
}

class _StartupLoaderState extends State<_StartupLoader> {
  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _initialize();
      }
    });
  }

  Future<void> _initialize() async {
    final destination = await widget.guard.resolveDestination(
      context,
      widget.routerState,
    );

    if (!mounted) return;

    context.go(
      destination ?? StartupGuard.restrictedPath,
    );
  }

  @override
  Widget build(BuildContext context) {
    return const StartupScreen();
  }
}