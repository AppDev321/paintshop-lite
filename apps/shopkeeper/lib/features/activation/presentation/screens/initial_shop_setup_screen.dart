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
  final _form = GlobalKey<FormState>();
  final _owner = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  late Future<ActivationDetails> _details;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _details = ref.read(activationControllerProvider).details();
  }

  @override
  void dispose() {
    _owner.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(activationControllerProvider)
          .complete(
            ownerName: _owner.text,
            phone: _phone.text,
            address: _address.text,
          );
      if (mounted) widget.onCompleted();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Setup save nahi ho saka. Dobara koshish karein.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Shop Setup'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: FutureBuilder<ActivationDetails>(
          future: _details,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: AppButton(
                  label: 'Dobara koshish karein',
                  onPressed: () {
                    setState(
                      () => _details = ref
                          .read(activationControllerProvider)
                          .details(),
                    );
                  },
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
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Icon(
                          Icons.storefront_outlined,
                          size: 48,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text(
                          details.shopName,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        const Text(
                          'Shop ki baqi maloomat darj karein.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.xl),
                        AppTextField(
                          label: 'Malik ka naam',
                          controller: _owner,
                          enabled: !_saving,
                          validator: (value) =>
                              (value ?? '').trim().isEmpty ||
                                  (value ?? '').trim().length > 120
                              ? 'Durust naam likhein.'
                              : null,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        AppTextField(
                          label: 'Mobile number',
                          controller: _phone,
                          hint: '03XXXXXXXXX',
                          enabled: !_saving,
                          keyboardType: TextInputType.phone,
                          validator: (value) =>
                              RegExp(r'^(?:03[0-9]{9}|\+923[0-9]{9})$')
                                  .hasMatch((value ?? '').trim())
                              ? null
                              : 'Durust mobile number likhein.',
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        AppTextField(
                          label: 'Shop ka pata (optional)',
                          controller: _address,
                          enabled: !_saving,
                          maxLines: 2,
                          validator: (value) =>
                              (value ?? '').trim().length > 300
                              ? 'Pata mukhtasar rakhein.'
                              : null,
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: AppSpacing.lg),
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.xl),
                        AppButton(
                          label: 'Save Karein',
                          onPressed: _save,
                          loading: _saving,
                          fullWidth: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
