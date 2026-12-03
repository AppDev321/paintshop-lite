import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/worker_summary.dart';

class WorkerForm extends StatefulWidget {
  const WorkerForm({super.key, this.worker});

  final WorkerSummary? worker;

  @override
  State<WorkerForm> createState() => _WorkerFormState();
}

class _WorkerFormState extends State<WorkerForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.worker?.name);
  late final _phone = TextEditingController(text: widget.worker?.phone);

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState!.validate()) {
      Navigator.pop(
        context,
        WorkerDetails(name: _name.text, phone: _phone.text),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          label: 'Worker ka naam',
          prefixIcon: Icons.person_outline,
          controller: _name,
          validator: WorkerDetails.validateName,
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Mobile number (optional)',
          prefixIcon: Icons.phone_outlined,
          controller: _phone,
          keyboardType: TextInputType.phone,
          validator: WorkerDetails.validatePhone,
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Save Karein',
          icon: Icons.check,
          fullWidth: true,
          onPressed: _submit,
        ),
      ],
    ),
  );
}
