import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/supabase_provider.dart';
import '../../../core/theme/app_spacing.dart';
import '../../auth/data/admin_auth_repository.dart';

class AdminSettingsScreen extends ConsumerWidget {
  const AdminSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(supabaseProvider).auth.currentUser;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.xl),
      children: [
        Text('Settings', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: AppSpacing.lg),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('Admin account'),
                subtitle: Text(user?.email ?? 'Unknown account'),
              ),
              const ListTile(
                leading: Icon(Icons.verified_user_outlined),
                title: Text('Account security'),
                subtitle: Text('Two-step verification required'),
              ),
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Sign out'),
                onTap: () async {
                  try {
                    await ref.read(adminAuthRepositoryProvider).signOut();
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Could not sign out. Try again.'),
                        ),
                      );
                    }
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const Card(
          child: Column(
            children: [
              ListTile(
                leading: Icon(Icons.calendar_today_outlined),
                title: Text('Billing timezone'),
                subtitle: Text('Asia/Karachi (Pakistan)'),
              ),
              ListTile(
                leading: Icon(Icons.schedule),
                title: Text('Subscription grace period'),
                subtitle: Text('7 days'),
              ),
              ListTile(
                leading: Icon(Icons.key),
                title: Text('Activation code validity'),
                subtitle: Text('24 hours, single use'),
              ),
              ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('Offline device access'),
                subtitle: Text(
                  'Remote changes require a connection or a new signed license.',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
