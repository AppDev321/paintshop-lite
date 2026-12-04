import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../data/activation_storage.dart';
import '../../controllers/activation_controller.dart';

class InitialShopSetupScreen extends ConsumerStatefulWidget {
  const InitialShopSetupScreen({super.key, required this.onCompleted});
  final VoidCallback onCompleted;

  @override
  ConsumerState<InitialShopSetupScreen> createState() =>
      _InitialShopSetupScreenState();
}

class _InitialShopSetupScreenState
    extends ConsumerState<InitialShopSetupScreen> {
  late Future<ActivationDetails> _details;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _details = ref.read(activationControllerProvider).details();
  }

  Future<void> _continue() async {
    if (_saving) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(activationControllerProvider).confirmWelcome();
      if (mounted) {
        widget.onCompleted();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Shop setup nahi ho saka. Admin se maloomat check karwayein aur dobara koshish karein.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Khush Aamdeed'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: FutureBuilder<ActivationDetails>(
          future: _details,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Shop ki maloomat nahi mil saki. Internet check karein ya admin se rabta karein.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      AppButton(
                        label: 'Dobara koshish karein',
                        onPressed: () {
                          setState(
                            () => _details = ref
                                .read(activationControllerProvider)
                                .details(),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              );
            }
            final details = snapshot.data;
            if (details == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: CircleAvatar(
                          radius: 40,
                          backgroundColor: theme.colorScheme.primaryContainer,
                          child: Icon(
                            Icons.storefront_outlined,
                            size: 40,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Text(
                        'Khush Aamdeed!',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Aap ki device kamyabi se shop ke saath connect ho gayi hai.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppSpacing.xl),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.check_circle,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      'Device activated',
                                      style: TextStyle(
                                        color: theme.colorScheme.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.md),
                              Text(
                                details.shopName,
                                style: theme.textTheme.titleLarge,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              const Divider(),
                              const SizedBox(height: AppSpacing.md),
                              _detail(
                                Icons.person_outline,
                                'Malik ka naam',
                                details.ownerName ?? '—',
                              ),
                              _detail(
                                Icons.phone_outlined,
                                'Mobile number',
                                details.phone ?? '—',
                              ),
                              _detail(
                                Icons.location_on_outlined,
                                'Shop ka pata',
                                (details.address?.trim().isNotEmpty ?? false)
                                    ? details.address!
                                    : 'Darj nahi hai',
                              ),
                              _detail(
                                Icons.devices_outlined,
                                'Device code',
                                details.deviceCode,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'Yeh maloomat Super Admin se mili hain.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          _error!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.xl),
                      AppButton(
                        label: 'Shuru Karein',
                        onPressed: _saving ? null : _continue,
                        loading: _saving,
                        fullWidth: true,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _detail(IconData icon, String label, String value) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text(value),
    subtitle: Text(label),
  );
}
