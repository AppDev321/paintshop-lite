import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/admin_ui.dart';

import '../../../core/widgets/app_widgets.dart';
import '../../shops/controllers/shop_controller.dart';
import '../../subscriptions/domain/subscription_summary.dart';
import '../controllers/device_controller.dart';
import 'shop_access_dialog.dart';
import '../data/license_download.dart';

class DeviceScreen extends ConsumerStatefulWidget {
  const DeviceScreen({super.key});
  @override
  ConsumerState<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends ConsumerState<DeviceScreen> {
  String? _selected;
  bool _busy = false;
  Future<void> _errorDialog(String title, String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  String _deviceError(Object error) {
    final message = error is PostgrestException
        ? error.message.toLowerCase()
        : '';
    if (message.contains('device limit')) {
      return 'All allowed device slots are occupied. Increase the limit in Manage access or revoke an unused device.';
    }
    if (message.contains('shop not active')) {
      return 'The shop is suspended or inactive. Activate the shop first.';
    }
    if (message.contains('subscription')) {
      return 'An active subscription is required.';
    }
    return 'Could not complete the request. Check access and try again.';
  }

  Future<void> _reactivate(String shopId, Map<String, dynamic> device) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reactivate device?'),
        content: Text(
          'Restore access for ${device['device_name']} without deleting existing records?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reactivate'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(deviceControllerProvider)
          .reactivate(shopId, device['id'].toString());
    } catch (error) {
      await _errorDialog('Unable to reactivate', _deviceError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _code(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final code = await ref.read(deviceControllerProvider).activationCode(id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Activation code'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                code,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.md),
              const Text(
                'One-time code. Expires in 24 hours. Creating another code invalidates older unused codes. Share only with the intended shop.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
              },
              child: const Text('Copy'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      await _errorDialog(
        'Cannot generate activation code',
        _deviceError(error),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download(
    Map<String, dynamic> shop,
    Map<String, dynamic> device,
  ) async {
    final id = device['id'].toString();
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await ref.read(deviceControllerProvider).issueLicense(id);
      if (!mounted) return;
      final filename = downloadLicense(
        result,
        id,
        shopName: shop['name'].toString(),
        deviceName: device['device_name'].toString(),
        deviceCode: device['device_code'].toString(),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('License download requested: $filename')),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not issue license. Check subscription, device and admin access.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke(String shop, Map<String, dynamic> device) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revoke device?'),
        content: Text(
          '${device['device_name']} will lose server access. An offline device cannot be stopped immediately. Existing records are preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revoke'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(deviceControllerProvider)
          .revoke(shop, device['id'].toString());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not revoke device.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.xxl),
    child: ref
        .watch(shopsProvider)
        .when(
          loading: () => const AppLoading(),
          error: (_, _) => AppErrorState(
            message: 'Unable to load shops',
            onRetry: () => ref.invalidate(shopsProvider),
          ),
          data: (shops) {
            if (shops.isEmpty) {
              return const AppEmptyState(message: 'Add a shop first');
            }
            final shop = shops.firstWhere(
              (s) => s['id'] == _selected,
              orElse: () => shops.first,
            );
            final id = shop['id'].toString();
            final devices = ref.watch(devicesProvider(id)).asData?.value;
            final used = devices?.where((d) => d['status'] == 'active').length;
            final limit = shop['connectivity_mode'] == 'offline_only'
                ? 1
                : (shop['max_devices'] as num).toInt();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AdminPageHeader(
                  'Devices',
                  'Manage activations, device access and signed licenses.',
                ),
                const SizedBox(height: AppSpacing.lg),
                DropdownButtonFormField<String>(
                  key: ValueKey(id),
                  initialValue: id,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Shop'),
                  items: [
                    for (final s in shops)
                      DropdownMenuItem(
                        value: s['id'].toString(),
                        child: Text(
                          s['name'].toString(),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _selected = v),
                ),
                const SizedBox(height: AppSpacing.lg),
                AdminInfo(
                  used == null
                      ? 'Loading device usage…'
                      : 'Active devices: $used / $limit · Available slots: ${limit > used ? limit - used : 0}',
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${shop['status']} · ${shop['connectivity_mode'] == 'online_offline' ? 'Online + Offline' : 'Offline only'} · Limit: ${shop['max_devices']}',
                    ),
                    AppButton(
                      label: 'Manage access & device limit',
                      onPressed: _busy
                          ? null
                          : () => showDialog<void>(
                              context: context,
                              builder: (_) => ShopAccessDialog(shop: shop),
                            ),
                    ),
                    AppButton(
                      label: 'Generate activation code',
                      loading: _busy,
                      onPressed: () => _code(id),
                    ),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: () => ref.invalidate(devicesProvider(id)),
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),
                Expanded(
                  child: ref
                      .watch(devicesProvider(id))
                      .when(
                        loading: () => const AppLoading(),
                        error: (_, _) => AppErrorState(
                          message: 'Unable to load devices',
                          onRetry: () => ref.invalidate(devicesProvider(id)),
                        ),
                        data: (devices) => devices.isEmpty
                            ? const AppEmptyState(
                                message: 'No registered devices',
                              )
                            : ListView.builder(
                                itemCount: devices.length,
                                itemBuilder: (_, i) {
                                  final d = devices[i];
                                  return Card(
                                    child: ListTile(
                                      leading: AdminIconTile(
                                        d['platform'] == 'windows'
                                            ? Icons.computer
                                            : Icons.phone_android,
                                      ),
                                      title: Text(
                                        '${d['device_name']} · ${d['device_code']}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                      subtitle: Text(
                                        '${d['status']} · ${d['platform']} · Last contact: ${billingDate(d['last_seen_at'])}',
                                      ),
                                      trailing: d['status'] == 'active'
                                          ? Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (shop['status'] == 'active')
                                                  IconButton(
                                                    tooltip: 'Download signed license',
                                                    icon: const Icon(
                                                      Icons.download,
                                                    ),
                                                    onPressed: _busy
                                                        ? null
                                                        : () => _download(
                                                            shop,
                                                            d,
                                                          ),
                                                  ),
                                                TextButton(
                                                  onPressed: _busy
                                                      ? null
                                                      : () => _revoke(id, d),
                                                  child: const Text('Revoke'),
                                                ),
                                              ],
                                            )
                                          : TextButton(
                                              onPressed: _busy
                                                  ? null
                                                  : () => _reactivate(id, d),
                                              child: const Text('Reactivate'),
                                            ),
                                    ),
                                  );
                                },
                              ),
                      ),
                ),
              ],
            );
          },
        ),
  );
}
