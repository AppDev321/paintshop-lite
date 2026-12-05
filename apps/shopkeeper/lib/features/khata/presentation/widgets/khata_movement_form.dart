import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/models/lite_payment.dart';
import '../../../subscription/data/license_lifecycle_state.dart';
import 'khata_movement_summary.dart';

typedef KhataFormValue = ({int amount, PaymentMethod method, String notes});

class KhataMovementForm extends ConsumerStatefulWidget {
  const KhataMovementForm({
    super.key,
    this.previousDue = false,
    this.maximum,
    this.currentBalance,
    this.personName,
    this.painter = false,
  });

  final bool previousDue, painter;
  final int? maximum, currentBalance;
  final String? personName;

  @override
  ConsumerState<KhataMovementForm> createState() => _KhataMovementFormState();
}

class _KhataMovementFormState extends ConsumerState<KhataMovementForm> {
  final _key = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;
  bool _submitted = false;

  String? _validateAmount(String? value) {
    try {
      final amount = Money.parse(value ?? '');
      if (amount <= 0 || amount > 99999999999) {
        return 'Sahi raqam likhein.';
      }
      if (widget.maximum != null && amount > widget.maximum!) {
        return 'Raqam baqi hisaab se zyada nahi ho sakti.';
      }
      return null;
    } on FormatException catch (error) {
      return error.message;
    }
  }

  int? get _validAmount => _validateAmount(_amount.text) == null
      ? Money.parse(_amount.text)
      : null;

  void _fullAmount() {
    final maximum = widget.maximum;
    if (maximum == null || maximum <= 0 || maximum > 99999999999) return;
    final text = Money.format(maximum);
    _amount.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {});
  }

  void _submit() {
    if (_submitted || !(_key.currentState?.validate() ?? false)) return;
    final amount = _validAmount;
    if (amount == null) return;
    _submitted = true;
    Navigator.pop<KhataFormValue>(context, (
      amount: amount,
      method: _method,
      notes: _notes.text.trim(),
    ));
  }

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blocked = !widget.previousDue && ref.watch(licenseLifecycleProvider.select((value) => value?.canWrite == false));
    final amount = _validAmount;
    final balance = widget.currentBalance ?? widget.maximum;
    final remaining = balance == null || amount == null
        ? null
        : widget.previousDue ? balance + amount : balance - amount;
    final label = widget.painter ? 'Baqi commission' : 'Baqi udhar';
    final action = widget.previousDue ? 'Udhar darj karein'
        : widget.painter ? 'Payment save karein' : 'Wasooli save karein';
    final tone = widget.previousDue || widget.painter
        ? AppColors.warningText : theme.colorScheme.primary;
    final error = _amount.text.isEmpty ? null : _validateAmount(_amount.text);

    return Form(
      key: _key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (balance != null || (widget.personName?.isNotEmpty ?? false))
            KhataMovementSummary(
              name: widget.personName,
              painter: widget.painter,
              previousDue: widget.previousDue,
              balance: balance,
            ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: widget.previousDue ? 'Purane udhar ki raqam (Rs.)' : 'Raqam (Rs.)',
            hint: '0',
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            validator: _validateAmount,
            onChanged: (_) => setState(() {}),
          ),
          if (error != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(error, style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            )),
          ],
          if (!widget.previousDue && widget.maximum != null &&
              widget.maximum! > 0 && widget.maximum! <= 99999999999) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: Alignment.centerRight,
              child: ActionChip(
                avatar: const Icon(LucideIcons.check, size: 16),
                label: const Text('Poori raqam'),
                onPressed: _fullAmount,
              ),
            ),
          ],
          if (!widget.previousDue) ...[
            const SizedBox(height: AppSpacing.sm),
            Text('Payment ka tareeqa', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                ChoiceChip(
                  avatar: const Icon(LucideIcons.wallet, size: 18),
                  label: const Text('Cash'),
                  selected: _method == PaymentMethod.cash,
                  onSelected: (_) => setState(() => _method = PaymentMethod.cash),
                ),
                ChoiceChip(
                  avatar: const Icon(LucideIcons.smartphone, size: 18),
                  label: const Text('Online'),
                  selected: _method == PaymentMethod.online,
                  onSelected: (_) => setState(() => _method = PaymentMethod.online),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            label: 'Note (optional)',
            controller: _notes,
            textInputAction: TextInputAction.done,
          ),
          if (widget.previousDue) ...[
            const SizedBox(height: AppSpacing.xs),
            Text('Yeh sirf khata mein udhar add karega, cash ya online payment nahi.',
              style: theme.textTheme.bodySmall),
          ],
          if (remaining != null) ...[
            const SizedBox(height: AppSpacing.md),
            KhataMovementPreview(
              label: '$label (save ke baad)',
              balance: remaining,
              color: remaining == 0 ? AppColors.successText : tone,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: action,
            icon: LucideIcons.check,
            fullWidth: true,
            onPressed: blocked || amount == null || _submitted ? null : _submit,
          ),
        ],
      ),
    );
  }
}
