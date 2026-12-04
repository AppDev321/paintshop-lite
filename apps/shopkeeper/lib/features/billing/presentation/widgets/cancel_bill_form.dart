import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';

class CancelBillForm extends StatefulWidget {
  const CancelBillForm({super.key});
  @override
  State<CancelBillForm> createState() => _CancelBillFormState();
}

class _CancelBillFormState extends State<CancelBillForm> {
  final _reason = TextEditingController();
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Bill cancel ho jayega. Purana record mehfooz rahega.'),
      const SizedBox(height: AppSpacing.md),
      AppTextField(
        label: 'Cancel ki wajah',
        controller: _reason,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: AppSpacing.lg),
      AppButton(
        label: 'Sale Cancel Karein',
        onPressed: _reason.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _reason.text.trim()),
      ),
    ],
  );
}
