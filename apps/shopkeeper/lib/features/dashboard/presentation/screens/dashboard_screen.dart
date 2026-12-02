import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/data/billing_repository.dart';
import '../../../reports/data/reports_repository.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool _checking = false;
  bool _prompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkOpening());
  }

  Future<void> _checkOpening() async {
    if (!mounted || _checking || _prompted) return;
    _checking = true;
    try {
      final accounts = await ref
          .read(reportsRepositoryProvider)
          .openingAccounts();
      if (!mounted) return;
      if (accounts.isEmpty) {
        _prompted = true;
        return;
      }
      _prompted = true;
      final input = await showAppBottomSheet<_OpeningInput>(
        context,
        title: 'Shop Opening',
        heightFactor: .85,
        builder: (_) => _OpeningForm(accounts: accounts),
      );
      if (input == null || !mounted) {
        _prompted = false;
        return;
      }
      await ref
          .read(billingRepositoryProvider)
          .openDay(input.amounts, reason: input.reason);
      if (mounted) showAppMessage(context, 'Aaj ki opening save ho gayi.');
    } catch (error) {
      _prompted = false;
      if (mounted) {
        final message = error is StateError
            ? error.message.toString()
            : error is FormatException
            ? error.message
            : 'Opening save nahi ho saki. Dobara koshish karein.';
        showAppMessage(context, message, isError: true);
      }
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppButton(
          label: 'Naya Bill',
          icon: LucideIcons.receiptText,
          fullWidth: true,
          onPressed: () => context.go('/bills'),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Aaj Ka Hisaab',
          icon: LucideIcons.calendarDays,
          style: AppButtonStyle.secondary,
          fullWidth: true,
          onPressed: () => context.go('/daily'),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Maal Aur Rate',
          icon: LucideIcons.package,
          style: AppButtonStyle.secondary,
          fullWidth: true,
          onPressed: () => context.go('/products'),
        ),
      ],
    ),
  );
}

class _OpeningInput {
  const _OpeningInput(this.amounts, this.reason);
  final Map<String, int> amounts;
  final String reason;
}

class _OpeningForm extends StatefulWidget {
  const _OpeningForm({required this.accounts});
  final List<Map<String, Object?>> accounts;

  @override
  State<_OpeningForm> createState() => _OpeningFormState();
}

class _OpeningFormState extends State<_OpeningForm> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  late final _fields = {
    for (final account in widget.accounts)
      account['id']! as String: TextEditingController(
        text: Money.format(
          ((account['balance'] as int?) ?? 0).clamp(0, 99999999999),
        ),
      ),
  };

  @override
  void dispose() {
    _reason.dispose();
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  int? _parse(String value) {
    try {
      return Money.parse(value);
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Aaj shop mein kitni raqam mojood hai?',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Har account ki asal raqam likhein. Zero bhi theek hai.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          for (final account in widget.accounts) ...[
            AppTextField(
              label: account['name']! as String,
              controller: _fields[account['id']],
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (value) {
                final amount = _parse(value ?? '');
                return amount == null || amount < 0 || amount > 99999999999
                    ? 'Zero ya us se zyada sahi raqam likhein.'
                    : null;
              },
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          AppTextField(
            label: 'Farq ki wajah (optional)',
            controller: _reason,
            maxLines: 2,
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: 'Confirm & Open Shop',
            icon: LucideIcons.check,
            fullWidth: true,
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(
                context,
                _OpeningInput({
                  for (final entry in _fields.entries)
                    entry.key: _parse(entry.value.text)!,
                }, _reason.text.trim()),
              );
            },
          ),
        ],
      ),
    );
  }
}
