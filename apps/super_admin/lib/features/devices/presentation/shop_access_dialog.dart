import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
  String? _keepDevice;
  bool _syncConfirmed = false;
  List<String> _confirmedDevices = const [];
  bool _matchesConfirmed(List<String> ids) =>
      _confirmedDevices.length == ids.length && _confirmedDevices.every(ids.contains);
  String get _shopId => widget.shop['id'].toString();
  bool get _converting => !_online && widget.shop['connectivity_mode'] == 'online_offline';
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
    final active = _converting
        ? ref.read(devicesProvider(_shopId)).asData?.value
            .where((d) => d['status'] == 'active').toList()
        : null;
    final ids = active?.map((d) => d['id'].toString()).toList();
    final keep = ids?.isEmpty == true ? null : ids?.length == 1 ? ids!.single : _keepDevice;
    if (_converting && (ids == null || !_syncConfirmed ||
        !_matchesConfirmed(ids) || (ids.isNotEmpty && !ids.contains(keep)))) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_converting) {
        await ref.read(deviceControllerProvider).convertOffline(
          _shopId, _status, keep, _confirmedDevices, _syncConfirmed,
        );
      } else {
        await ref
          .read(deviceControllerProvider)
          .configure(
            widget.shop['id'].toString(),
            _status,
            _online,
            _online ? int.parse(_limit.text) : 1,
          );
      }
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          final code = error is PostgrestException ? error.message : '';
          _error = switch (code) {
            'DEVICE_LIST_CHANGED' || 'INVALID_KEEP_DEVICE' =>
              'The active device list changed. Review the refreshed list and confirm again.',
            'SHOP_MODE_CHANGED' => 'Shop mode changed. Close this dialog and reopen Manage access.',
            'SYNC_CONFIRMATION_REQUIRED' => 'Confirm that all devices have synced.',
            'DEVICE_LIMIT' => 'Revoke excess devices before reducing the online device limit.',
            _ => 'Unable to update. Check admin access and try again.',
          };
          if (_converting) {
            _syncConfirmed = false;
            _keepDevice = null;
          }
        });
        if (_converting) ref.invalidate(devicesProvider(_shopId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final devices = _converting ? ref.watch(devicesProvider(_shopId)) : null;
    final active = devices?.asData?.value.where((d) => d['status'] == 'active').toList();
    final ids = active?.map((d) => d['id'].toString()).toList();
    final keep = ids?.isEmpty == true ? null : ids?.length == 1 ? ids!.single : _keepDevice;
    final canSave = !_busy && (!_converting || (ids != null && _syncConfirmed &&
        _matchesConfirmed(ids) && (ids.isEmpty || ids.contains(keep))));
    return AlertDialog(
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
                onChanged: _busy ? null : (v) {
                  setState(() {
                    _online = v;
                    _syncConfirmed = false;
                    _keepDevice = null;
                    _error = null;
                  });
                  if (_converting) ref.invalidate(devicesProvider(_shopId));
                },
              ),
              if (!_online)
                const AdminInfo(
                  'Allowed devices: 1. Enable Online access to change the device limit.',
                ),
              if (_converting) ...[
                const SizedBox(height: AppSpacing.md),
                if (devices?.hasError == true)
                  AppErrorState(
                    message: 'Unable to load active devices.',
                    onRetry: () => ref.invalidate(devicesProvider(_shopId)),
                  )
                else if (ids == null)
                  const Center(child: CircularProgressIndicator())
                else ...[
                  if (ids.isNotEmpty)
                    DropdownButtonFormField<String>(
                      key: ValueKey('${ids.join(',')}:${keep ?? ''}'),
                      initialValue: ids.contains(keep) ? keep : null,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Device to keep active'),
                      items: [
                        for (final d in active!)
                          DropdownMenuItem(
                            value: d['id'].toString(),
                            child: Text(
                              "${d['device_code']} — ${d['device_name']}",
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _busy ? null : (value) => setState(() {
                        _keepDevice = value;
                        _syncConfirmed = false;
                      }),
                    ),
                  if (ids.isEmpty)
                    const AdminInfo('No active devices. One device may be activated after conversion.'),
                  if (ids.length > 1 && ids.contains(keep)) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Devices to revoke: ${active!.where((d) => d['id'].toString() != keep).map((d) => d['device_code']).join(', ')}',
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  const AdminInfo(
                    'Stop entering new records on all devices, sync each device and verify zero pending, failed or conflicted records. Revoked devices may retain offline access until their next online verification. Existing records are not deleted.',
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('I confirm all active devices have finished syncing.'),
                    value: _syncConfirmed && _matchesConfirmed(ids),
                    onChanged: _busy ? null : (value) => setState(() {
                      _syncConfirmed = value == true;
                      _confirmedDevices = _syncConfirmed ? List<String>.of(ids) : const [];
                    }),
                  ),
                ],
              ],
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
      AppButton(label: _converting ? 'Convert to offline' : 'Save access', loading: _busy, onPressed: canSave ? _save : null),
    ],
  );
  }
}
