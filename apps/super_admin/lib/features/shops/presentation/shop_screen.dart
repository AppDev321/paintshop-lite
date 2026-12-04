import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/admin_ui.dart';

import '../../../core/widgets/app_widgets.dart';
import '../controllers/shop_controller.dart';
import '../../devices/presentation/shop_access_dialog.dart';
import 'widgets/shop_form.dart';

class ShopScreen extends ConsumerStatefulWidget {
  const ShopScreen({super.key});
  @override
  ConsumerState<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends ConsumerState<ShopScreen> {
  String _query = '';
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
              onPressed: () => _edit(),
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
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (_) => ShopAccessDialog(shop: s),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Edit shop',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => _edit(s),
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
