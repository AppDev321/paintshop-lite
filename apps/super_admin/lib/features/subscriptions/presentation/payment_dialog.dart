import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/admin_ui.dart';

import '../../../core/widgets/app_widgets.dart';
import '../controllers/subscription_controller.dart';
import '../domain/subscription_summary.dart';

class PaymentDialog extends ConsumerStatefulWidget {
  const PaymentDialog({super.key, required this.summary});
  final SubscriptionSummary summary;
  @override
  ConsumerState<PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends ConsumerState<PaymentDialog> {
  final _form = GlobalKey<FormState>();
  final _operation = paymentOperationId();
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  DateTime _date = pakistanDay(DateTime.now());
  int _months = 1;
  String _plan = 'monthly';
  String _method = 'Cash';
  bool _busy = false;
  bool _attempted = false;
  String? _error;
  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  int? _paisa(String value) {
    if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(value.trim())) return null;
    final parts = value.trim().split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _attempted = true;
      _error = null;
    });
    try {
      await ref
          .read(paymentControllerProvider)
          .record(
            shop: widget.summary.shop['id'].toString(),
            operation: _operation,
            date: _date,
            amount: _paisa(_amount.text)!,
            months: _months,
            plan: _plan,
            method: _method,
            reference: _reference.text,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Payment could not be confirmed. Retry the same request or check payment history before creating another.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    titlePadding: const EdgeInsets.fromLTRB(28, 28, 28, 12),
    contentPadding: const EdgeInsets.fromLTRB(28, 8, 28, 20),
    actionsPadding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
    title: Text('Subscription — ${widget.summary.shop['name']}'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Payment date'),
                subtitle: Text(billingDate(_date.toIso8601String())),
                trailing: const Icon(Icons.calendar_today),
                onTap: _attempted
                    ? null
                    : () async {
                        final today = pakistanDay(DateTime.now());
                        final selected = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime(2020),
                          lastDate: today,
                        );
                        if (selected != null && mounted) {
                          setState(
                            () => _date = DateTime.utc(
                              selected.year,
                              selected.month,
                              selected.day,
                            ),
                          );
                        }
                      },
              ),
              const SizedBox(height: AppSpacing.lg),
              AppTextField(
                label: 'Amount (PKR)',
                controller: _amount,
                enabled: !_attempted,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (v) =>
                    _paisa(v ?? '') == null ? 'Enter a valid amount' : null,
              ),
              const SizedBox(height: AppSpacing.lg),
              DropdownButtonFormField<String>(
                initialValue: _plan,
                decoration: const InputDecoration(
                  labelText: 'Subscription plan',
                ),
                items: const [
                  DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                  DropdownMenuItem(value: 'lifetime', child: Text('Lifetime')),
                ],
                onChanged: _attempted
                    ? null
                    : (v) => setState(() => _plan = v!),
              ),
              const SizedBox(height: AppSpacing.lg),
              if (_plan == 'monthly')
                DropdownButtonFormField<int>(
                  initialValue: _months,
                  decoration: const InputDecoration(labelText: 'Months'),
                  items: [
                    for (final n in [1, 2, 3, 6, 12])
                      DropdownMenuItem(value: n, child: Text('$n month(s)')),
                  ],
                  onChanged: _attempted
                      ? null
                      : (v) => setState(() => _months = v!),
                ),
              const SizedBox(height: AppSpacing.lg),
              DropdownButtonFormField<String>(
                initialValue: _method,
                decoration: const InputDecoration(labelText: 'Method'),
                items: [
                  for (final m in [
                    'Cash',
                    'Bank',
                    'JazzCash',
                    'Easypaisa',
                    'Other',
                  ])
                    DropdownMenuItem(value: m, child: Text(m)),
                ],
                onChanged: _attempted
                    ? null
                    : (v) => setState(() => _method = v!),
              ),
              const SizedBox(height: AppSpacing.lg),
              AppTextField(
                label: 'Reference (optional)',
                controller: _reference,
                enabled: !_attempted,
              ),
              const SizedBox(height: AppSpacing.lg),
              AdminInfo(
                _plan == 'lifetime'
                    ? 'Lifetime has no automatic expiry. A new signed license is required on each device.'
                    : widget.summary.isLifetime
                    ? 'Monthly access replaces lifetime access. The new cycle begins on the payment date. Update the device license to enforce this change.'
                    : 'Early renewals extend the current period. Late payments start a new period on the payment date.',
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
        child: const Text('Close'),
      ),
      AppButton(label: 'Record payment', loading: _busy, onPressed: _save),
    ],
  );
}
