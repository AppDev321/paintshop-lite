import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../activation/data/activation_provider.dart';
import '../../data/subscription_access_provider.dart';
import '../../data/license_lifecycle_state.dart';

class OfflineLicenseImportScreen extends ConsumerStatefulWidget {
  const OfflineLicenseImportScreen({super.key});

  @override
  ConsumerState<OfflineLicenseImportScreen> createState() =>
      _OfflineLicenseImportScreenState();
}

class _OfflineLicenseImportScreenState
    extends ConsumerState<OfflineLicenseImportScreen> {
  static const _maxFileSize = 16384;
  bool _busy = false;
  String? _error;

  Future<void> _importLicense() async {
    if (_busy) {
      return;
    }
    final storage = ref.read(activationStorageProvider);
    final access = ref.read(subscriptionAccessProvider);
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final details = await storage.read();
      if (details == null) {
        throw const FormatException('Pehle device activate karein.');
      }
      if (!mounted) {
        return;
      }
      final file = await openFile();
      if (file == null || !mounted) {
        return;
      }
      if (!file.name.toLowerCase().endsWith('.license')) {
        throw const FormatException('Sirf .license file select karein.');
      }
      final length = await file.length();
      if (length == 0 || length > _maxFileSize) {
        throw const FormatException('License file ka size durust nahi hai.');
      }
      final bytes = <int>[];
      await for (final chunk in file.openRead(0, length)) {
        if (bytes.length + chunk.length > _maxFileSize) {
          throw const FormatException('License file bohat bari hai.');
        }
        bytes.addAll(chunk);
      }
      if (bytes.length != length) {
        throw const FormatException('License file dobara select karein.');
      }
      final String envelope;
      try {
        envelope = utf8.decode(bytes).trim();
      } on FormatException {
        throw const FormatException('License file ka format durust nahi hai.');
      }
      if (!mounted) {
        return;
      }
      final result = await access.accept(
        signedLicense: envelope,
        shopId: details.shopId,
        deviceId: details.deviceId,
      );
      if (!mounted) {
        return;
      }
      if (!result.canWrite) {
        setState(() {
          _error = result.reason ?? 'License qabool nahi hua.';
        });
        return;
      }
      ref.read(licenseLifecycleProvider.notifier).update(result);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('License kamyabi se save ho gaya.')),
      );
      context.go('/startup');
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'License file nahi parhi ja saki. Dobara koshish karein.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('License Renew Karein')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    size: 48,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Offline License Import',
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Admin se mili .license file select karein. Internet ki zaroorat nahi hai.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  if (_error != null) ...[
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    const SizedBox(height: 12),
                  ],
                  FilledButton.icon(
                    onPressed: _busy ? null : _importLicense,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.upload_file),
                    label: Text(
                      _busy
                          ? 'License check ho raha hai...'
                          : 'License File Select Karein',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _busy ? null : () => context.go('/startup'),
                    child: const Text('Wapas Jayein'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
