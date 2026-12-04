import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/app_widgets.dart';
import '../controllers/admin_auth_controller.dart';
import '../data/admin_auth_repository.dart';
import 'widgets/admin_auth_form.dart';

class AdminGate extends ConsumerWidget {
  const AdminGate({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accessState = ref.watch(adminAccessProvider);
    final repo = ref.watch(adminAuthRepositoryProvider);
    final userId = repo.client.auth.currentUser?.id;
    // Preserve only the unprivileged MFA form during a same-user refresh.
    // Never preserve the authorized application while access is being checked.
    final screen = accessState.when<Widget>(
      skipLoadingOnRefresh: false,
      skipLoadingOnReload: false,
      loading: () =>
          accessState.value?['status'] == 'mfa_required' && userId != null
          ? AdminAuthForm(key: ValueKey('mfa-$userId'), mfa: true)
          : const Scaffold(body: AppLoading()),
      error: (_, _) => Scaffold(
        body: AppErrorState(
          message: 'Admin access could not be verified.',
          onRetry: () => ref.invalidate(adminAccessProvider),
        ),
      ),
      data: (access) => switch (access['status']) {
        'authorized' => child,
        'signed_out' => const AdminAuthForm(key: ValueKey('login'), mfa: false),
        'mfa_required' => AdminAuthForm(
          key: ValueKey('mfa-$userId'),
          mfa: true,
        ),
        _ => Scaffold(
          body: AppEmptyState(
            message: 'Admin access denied.',
            actionLabel: 'Sign out',
            onAction: () async {
              await ref.read(adminAuthRepositoryProvider).signOut();
              ref.invalidate(adminAccessProvider);
            },
          ),
        ),
      },
    );
    if (identical(screen, child)) return child;

    // MaterialApp.router's builder is above its router Navigator. Auth
    // screens need their own Navigator/Overlay for text selection and menus.
    // Never mount the privileged router until admin access is authorized.
    return Navigator(
      key: const ValueKey('admin-auth-navigator'),
      pages: [
        MaterialPage<void>(
          key: const ValueKey('admin-auth-page'),
          child: screen,
        ),
      ],
      onDidRemovePage: (_) {},
    );
  }
}
