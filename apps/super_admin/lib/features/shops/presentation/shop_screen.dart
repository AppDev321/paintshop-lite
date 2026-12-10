import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/admin_ui.dart';

import '../../../core/widgets/app_widgets.dart';
import '../controllers/shop_controller.dart';
import '../data/shop_repository.dart';
import '../../devices/controllers/device_controller.dart';
import '../../devices/presentation/shop_access_dialog.dart';
import 'widgets/shop_form.dart';

class ShopScreen extends ConsumerStatefulWidget {
  const ShopScreen({super.key});
  @override
  ConsumerState<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends ConsumerState<ShopScreen> {
  String _query = '';
  String? _deletingShopId;

  Future<void> _delete(Map<String, dynamic> shop) async {
    if (_deletingShopId != null) return;
    final id = shop['id'] as String;
    final name = shop['name'] as String;
    var confirmation = '';
    final confirmed = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Delete shop permanently?'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(name, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.md),
                  const Text(
                    'All cloud data for this shop, including devices, activation codes, '
                    'subscriptions, sales, customers, painters and transaction history, '
                    'will be permanently deleted. This cannot be undone. '
                    'Uninstall the app and clear local data on offline devices separately.',
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  AppTextField(
                    label: 'Type DELETE to confirm',
                    onChanged: (value) =>
                        setDialogState(() => confirmation = value),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: confirmation == 'DELETE'
                  ? () => Navigator.pop(dialogContext, confirmation)
                  : null,
              child: const Text('Delete permanently'),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        confirmed == null ||
        confirmed != 'DELETE' ||
        _deletingShopId != null) {
      return;
    }
    setState(() => _deletingShopId = id);
    try {
      await ref.read(shopRepositoryProvider).deletePermanently(
        id: id,
        name: name,
        confirmation: confirmed,
      );
      if (!mounted) return;
      ref.invalidate(shopsProvider);
      ref.invalidate(subscriptionsProvider);
      ref.invalidate(devicesProvider(id));
      showAppMessage(context, 'Shop deleted permanently.');
    } catch (_) {
      if (!mounted) return;
      ref.invalidate(shopsProvider);
      ref.invalidate(subscriptionsProvider);
      ref.invalidate(devicesProvider(id));
      showAppMessage(
        context,
        'Could not confirm deletion. Refresh the shops list and check access.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _deletingShopId = null);
    }
  }

  Future<void> _edit([Map<String, dynamic>? shop]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => ShopForm(shop: shop),
    );
    if (saved == true && mounted) ref.invalidate(shopsProvider);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.xxl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.md,
          children: [
            const AdminPageHeader(
              'Shops',
              'Manage registered shops and owner information.',
            ),
            AppButton(
              label: 'Add shop',
              icon: Icons.add,
              onPressed: _deletingShopId == null ? () => _edit() : null,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(
          label: 'Search name, owner or phone',
          prefixIcon: Icons.search,
          onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
        ),
        const SizedBox(height: AppSpacing.lg),
        Expanded(
          child: ref
              .watch(shopsProvider)
              .when(
                loading: () => const AppLoading(),
                error: (_, _) => AppErrorState(
                  message: 'Unable to load shops',
                  onRetry: () => ref.invalidate(shopsProvider),
                ),
                data: (shops) {
                  final visible = shops
                      .where(
                        (s) => ['name', 'owner_name', 'phone'].any(
                          (k) => (s[k] ?? '').toString().toLowerCase().contains(
                            _query,
                          ),
                        ),
                      )
                      .toList();
                  if (visible.isEmpty) {
                    return const AppEmptyState(message: 'No shops found');
                  }
                  return ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (_, i) {
                      final s = visible[i];
                      return Card(
                        child: ListTile(
                          leading: const AdminIconTile(Icons.store_outlined),
                          title: Text(
                            s['name'].toString(),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          subtitle: Text(
                            [
                              s['owner_name'],
                              s['phone'],
                              s['connectivity_mode'] == 'online_offline'
                                  ? 'Online + Offline'
                                  : 'Offline only',
                            ].join(' · '),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AdminStatus(s['status'].toString()),
                              const SizedBox(width: AppSpacing.sm),
                              IconButton(
                                tooltip: 'Manage access',
                                icon: const Icon(Icons.settings_outlined),
                                onPressed: _deletingShopId != null ? null : () => showDialog<void>(
                                  context: context,
                                  builder: (_) => ShopAccessDialog(shop: s),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Edit shop',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: _deletingShopId == null ? () => _edit(s) : null,
                              ),
                              IconButton(
                                tooltip: 'Delete shop permanently',
                                color: Theme.of(context).colorScheme.error,
                                icon: _deletingShopId == s['id']
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.delete_outline),
                                onPressed: _deletingShopId == null ? () => _delete(s) : null,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
        ),
      ],
    ),
  );
}
