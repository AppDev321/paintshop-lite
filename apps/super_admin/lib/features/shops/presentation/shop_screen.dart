import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/admin_ui.dart';

import '../../../core/widgets/app_widgets.dart';
import '../controllers/shop_controller.dart';
import '../data/shop_repository.dart';
import '../../devices/presentation/shop_access_dialog.dart';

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
      builder: (_) => _ShopForm(shop: shop),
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

class _ShopForm extends ConsumerStatefulWidget {
  const _ShopForm({this.shop});
  final Map<String, dynamic>? shop;
  @override
  ConsumerState<_ShopForm> createState() => _ShopFormState();
}

class _ShopFormState extends ConsumerState<_ShopForm> {
  final _key = GlobalKey<FormState>();
  late final TextEditingController _name, _owner, _phone, _address, _limit;
  bool _online = false, _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    final s = widget.shop;
    _name = TextEditingController(text: s?['name']?.toString());
    _owner = TextEditingController(text: s?['owner_name']?.toString());
    _phone = TextEditingController(text: s?['phone']?.toString());
    _address = TextEditingController(text: s?['address']?.toString());
    _limit = TextEditingController(text: '1');
  }

  @override
  void dispose() {
    for (final c in [_name, _owner, _phone, _address, _limit]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v) =>
      v == null || v.trim().isEmpty ? 'Required' : null;
  Future<void> _save() async {
    if (_busy || !_key.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(shopRepositoryProvider).save({
        'name': _name.text.trim(),
        'owner_name': _owner.text.trim(),
        'phone': _phone.text.trim(),
        'address': _address.text.trim(),
        if (widget.shop == null) ...{
          'connectivity_mode': _online ? 'online_offline' : 'offline_only',
          'max_devices': _online ? int.parse(_limit.text) : 1,
        },
      }, id: widget.shop?['id'] as String?);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not save shop. Check access and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.shop == null ? 'Add shop' : 'Edit shop'),
    titlePadding: const EdgeInsets.fromLTRB(28, 28, 28, 12),
    contentPadding: const EdgeInsets.fromLTRB(28, 8, 28, 20),
    actionsPadding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Form(
          key: _key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AdminInfo(
                'Shop details are used automatically during device activation.',
              ),
              const SizedBox(height: AppSpacing.lg),
              AppTextField(
                label: 'Shop name',
                controller: _name,
                validator: _required,
              ),
              const SizedBox(height: AppSpacing.lg),
              AppTextField(
                label: 'Owner name',
                controller: _owner,
                validator: _required,
              ),
              const SizedBox(height: AppSpacing.lg),
              AppTextField(
                label: 'Phone',
                controller: _phone,
                validator: _required,
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: AppSpacing.lg),
              AppTextField(label: 'Address', controller: _address, maxLines: 2),
              const SizedBox(height: AppSpacing.lg),
              if (widget.shop == null) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Online access'),
                  subtitle: const Text('Enable cloud-connected devices'),
                  value: _online,
                  onChanged: _busy ? null : (v) => setState(() => _online = v),
                ),
                if (_online)
                  AppTextField(
                    label: 'Device limit',
                    controller: _limit,
                    keyboardType: TextInputType.number,
                    validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1
                        ? 'Enter a positive number'
                        : null,
                  ),
              ],
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      AppButton(label: 'Save', loading: _busy, onPressed: _save),
    ],
  );
}
