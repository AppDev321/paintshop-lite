import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/admin_ui.dart';

import '../../../core/widgets/app_widgets.dart';
import '../controllers/device_controller.dart';

class ShopAccessDialog extends ConsumerStatefulWidget {
  const ShopAccessDialog({super.key, required this.shop});
  final Map<String, dynamic> shop;
  @override
  ConsumerState<ShopAccessDialog> createState() => _ShopAccessDialogState();
}

class _ShopAccessDialogState extends ConsumerState<ShopAccessDialog> {
  late bool _online;
  late String _status;
  late final TextEditingController _limit;
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _online = widget.shop['connectivity_mode'] == 'online_offline';
    _status = widget.shop['status'].toString();
    _limit = TextEditingController(text: widget.shop['max_devices'].toString());
  }

  @override
  void dispose() {
    _limit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(deviceControllerProvider)
          .configure(
            widget.shop['id'].toString(),
            _status,
            _online,
            _online ? int.parse(_limit.text) : 1,
          );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Unable to update. Check access and revoke excess devices before reducing the limit.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    titlePadding: const EdgeInsets.fromLTRB(28, 28, 28, 12),
    contentPadding: const EdgeInsets.fromLTRB(28, 8, 28, 20),
    actionsPadding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
    title: Text('Access — ${widget.shop['name']}'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Shop status'),
                items: const [
                  DropdownMenuItem(value: 'active', child: Text('Active')),
                  DropdownMenuItem(
                    value: 'suspended',
                    child: Text('Suspended'),
                  ),
                  DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
                ],
                onChanged: _busy ? null : (v) => setState(() => _status = v!),
              ),
              const SizedBox(height: AppSpacing.lg),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Online access'),
                subtitle: const Text('Allow cloud-connected devices'),
                value: _online,
                onChanged: _busy ? null : (v) => setState(() => _online = v),
              ),
              if (!_online)
                const AdminInfo(
                  'Allowed devices: 1. Enable Online access to change the device limit.',
                ),
              if (_online)
                AppTextField(
                  label: 'Maximum active devices',
                  controller: _limit,
                  keyboardType: TextInputType.number,
                  validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1
                      ? 'Enter a positive number'
                      : null,
                ),
              const SizedBox(height: AppSpacing.md),
              const AdminInfo(
                'Offline-only shops allow one active device. Access changes do not delete data. Offline devices need an updated signed license or online verification to receive changes.',
              ),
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
      AppButton(label: 'Save access', loading: _busy, onPressed: _save),
    ],
  );
}
