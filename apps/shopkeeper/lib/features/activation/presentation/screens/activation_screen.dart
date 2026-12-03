import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../controllers/activation_controller.dart';
import '../../data/activation_service.dart';
import '../../data/activation_storage.dart';

class ActivationScreen extends ConsumerStatefulWidget {
  const ActivationScreen({super.key, this.onActivated});

  final void Function(ActivationDetails)? onActivated;

  @override
  ConsumerState<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends ConsumerState<ActivationScreen> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;
  ActivationDetails? _activated;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _activate() async {
    if (_busy || _activated != null || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    ActivationDetails? details;
    try {
      details = await ref
          .read(activationControllerProvider)
          .activate(activationCode: _code.text, deviceName: _name.text);
    } on ActivationFailure catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Activation nahi ho saki'),
            content: Text(error.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Theek hai'),
              ),
            ],
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Activation nahi ho saki. Dobara koshish karein.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || details == null) return;
    final activated = details;
    _code.clear();
    setState(() => _activated = activated);
    widget.onActivated?.call(activated);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activated = _activated;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Form(
                    key: _form,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Icon(
                          activated == null
                              ? Icons.lock_outline
                              : Icons.check_circle_outline,
                          size: 44,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text(
                          activated == null
                              ? 'Paint Shop Activate Karein'
                              : 'Device Activate Ho Gayi',
                          style: theme.textTheme.headlineSmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        if (activated != null) ...[
                          Text(activated.shopName, textAlign: TextAlign.center),
                          Text(
                            'Device: ${activated.deviceCode}',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          const Text(
                            'Shop setup aglay marhalay mein hoga.',
                            textAlign: TextAlign.center,
                          ),
                        ] else ...[
                          Text(
                            'Admin se mila activation code likhein. Pehli activation ke liye internet zaroori hai.',
                            style: theme.textTheme.bodyMedium,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: AppSpacing.xl),
                          AppTextField(
                            label: 'Activation Code',
                            hint: '12 characters',
                            controller: _code,
                            enabled: !_busy,
                            textInputAction: TextInputAction.next,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(12),
                            ],
                            validator: (value) =>
                                RegExp(
                                  r'^[A-Z2-9]{12}$',
                                ).hasMatch((value ?? '').trim().toUpperCase())
                                ? null
                                : '12 characters ka durust code likhein.',
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          AppTextField(
                            label: 'Device ka Naam',
                            hint: 'Misal: Shop Mobile',
                            controller: _name,
                            enabled: !_busy,
                            textInputAction: TextInputAction.done,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(100),
                            ],
                            validator: (value) => (value ?? '').trim().isEmpty
                                ? 'Device ka naam likhein.'
                                : null,
                            onSubmitted: (_) => _activate(),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: AppSpacing.lg),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.xl),
                          AppButton(
                            label: _busy
                                ? 'Activate Ho Raha Hai...'
                                : 'Activate Karein',
                            loading: _busy,
                            fullWidth: true,
                            onPressed: _busy ? null : _activate,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
