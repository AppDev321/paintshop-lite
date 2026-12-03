import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/khata.dart';

class KhataPersonForm extends StatefulWidget {
  const KhataPersonForm({super.key, required this.painter, this.person});
  final bool painter;
  final KhataPerson? person;
  @override
  State<KhataPersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends State<KhataPersonForm> {
  late final _name = TextEditingController(text: widget.person?.name);
  late final _phone = TextEditingController(text: widget.person?.phone);
  final _form = GlobalKey<FormState>();
  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.painter
              ? 'Painter ka naam aur mobile likhein.'
              : 'Customer ka naam aur mobile likhein.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: 'Naam',
          prefixIcon: LucideIcons.userRound,
          controller: _name,
          validator: (v) =>
              (v ?? '').trim().isEmpty ? 'Naam zaroori hai.' : null,
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          label: widget.painter ? 'Mobile (optional)' : 'Mobile',
          controller: _phone,
          prefixIcon: LucideIcons.phone,
          keyboardType: TextInputType.phone,
          validator: (v) {
            final phone = (v ?? '').trim().replaceAll(RegExp(r'[\s-]'), '');
            if (widget.painter && phone.isEmpty) {
              return null;
            }
            return RegExp(r'^(03\d{9}|\+923\d{9})$').hasMatch(phone)
                ? null
                : 'Sahi mobile likhein.';
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Save Karein',
          icon: LucideIcons.check,
          fullWidth: true,
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.pop(context, [_name.text, _phone.text]);
            }
          },
        ),
      ],
    ),
  );
}
