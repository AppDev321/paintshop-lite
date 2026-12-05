import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/admin_auth_controller.dart';
import '../../data/admin_auth_repository.dart';

class AdminAuthForm extends ConsumerStatefulWidget {
  const AdminAuthForm({super.key, required this.mfa});
  final bool mfa;
  @override
  ConsumerState<AdminAuthForm> createState() => AdminAuthFormState();
}

class AdminAuthFormState extends ConsumerState<AdminAuthForm> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  String? _factor, _secret, _error;
  bool _busy = false;
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(adminAuthRepositoryProvider);
      if (!widget.mfa) {
        await repo.signIn(_email.text, _password.text);
      } else if (_factor == null) {
        final factors = await repo.factors();
        if (!mounted) return;
        if (factors.isNotEmpty) {
          _factor = factors.first.id;
        } else {
          final enrollment = await repo.enroll();
          if (!mounted) return;
          _factor = enrollment.id;
          _secret = enrollment.totp?.secret;
          if (_secret == null || _secret!.isEmpty) {
            _factor = null;
            throw StateError('Authenticator setup key was not returned.');
          }
        }
      } else {
        await repo.verify(_factor!, _code.text);
      }
      if (mounted && (!widget.mfa || _code.text.isNotEmpty)) {
        ref.invalidate(adminAccessProvider);
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Unable to verify. Check your details and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.shopping_bag_outlined,
                    size: 40,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Shop POS Admin',
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (!widget.mfa) ...[
                    AppTextField(
                      label: 'Email',
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      label: 'Password',
                      controller: _password,
                      obscureText: true,
                    ),
                  ] else ...[
                    const Text('Two-step verification'),
                    if (_secret != null) ...[
                      const Text(
                        'Add this setup key to your authenticator app:',
                      ),
                      SelectableText(_secret!),
                      TextButton.icon(
                        onPressed: () async {
                          try {
                            await Clipboard.setData(
                              ClipboardData(text: _secret!),
                            );
                            if (!mounted) return;
                            // ignore: use_build_context_synchronously
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Setup key copied')),
                            );
                          } catch (_) {
                            if (mounted) {
                              setState(
                                () => _error =
                                    'Could not copy. Select the key manually.',
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.copy),
                        label: const Text('Copy setup key'),
                      ),
                    ],
                    if (_factor != null)
                      AppTextField(
                        label: 'Authenticator code',
                        controller: _code,
                        keyboardType: TextInputType.number,
                      ),
                  ],
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                  AppButton(
                    label: !widget.mfa
                        ? 'Sign in'
                        : _factor == null
                        ? 'Set up verification'
                        : 'Verify',
                    loading: _busy,
                    fullWidth: true,
                    onPressed: _submit,
                  ),
                  if (widget.mfa)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              await ref
                                  .read(adminAuthRepositoryProvider)
                                  .signOut();
                              ref.invalidate(adminAccessProvider);
                            },
                      child: const Text('Sign out'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
