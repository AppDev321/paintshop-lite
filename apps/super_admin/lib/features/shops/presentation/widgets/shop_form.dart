import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/admin_ui.dart';

import '../../../../core/widgets/app_widgets.dart';
import '../../data/shop_repository.dart';

class ShopForm extends ConsumerStatefulWidget {
  const ShopForm({super.key, this.shop});
  final Map<String, dynamic>? shop;
  @override
  ConsumerState<ShopForm> createState() => ShopFormState();
}

class ShopFormState extends ConsumerState<ShopForm> {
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
