import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/bill.dart';

class PainterCommissionForm extends StatefulWidget {
  const PainterCommissionForm({
    super.key,
    required this.search,
    required this.total,
    required this.excludedIds,
  });

  final Future<List<BillPainter>> Function(String) search;
  final int total;
  final Set<String> excludedIds;

  @override
  State<PainterCommissionForm> createState() => _PainterCommissionFormState();
}

class _PainterCommissionFormState extends State<PainterCommissionForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _amount = TextEditingController(text: '0');
  BillPainter? _selected;
  bool _new = false;
  String _query = '';
  bool _percent = false;
  Timer? _timer;
  late Future<List<BillPainter>> _results = widget.search('');

  @override
  void dispose() {
    _timer?.cancel();
    _name.dispose();
    _phone.dispose();
    _amount.dispose();
    super.dispose();
  }

  int? get _value {
    try {
      final value = Money.parse(_amount.text);
      if (_percent) {
        if (value > 10000) {
          return null;
        }
        return (widget.total * value + 5000) ~/ 10000;
      }
      return value;
    } on FormatException {
      return null;
    }
  }

  void _save() {
    if (!_form.currentState!.validate() || _value == null) {
      return;
    }
    Navigator.pop(
      context,
      PainterCommissionInput(
        painterId: _selected?.id,
        name: _selected?.name ?? _name.text.trim(),
        phone: _selected?.phone ?? _phone.text.trim(),
        amount: _value!,
      ),
    );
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
          if (_selected == null && !_new) ...[
            AppTextField(
              label: 'Painter talash karein',
              prefixIcon: LucideIcons.search,
              onChanged: (value) {
                _query = value.trim();
                _timer?.cancel();
                _timer = Timer(const Duration(milliseconds: 250), () {
                  if (mounted) {
                    setState(() => _results = widget.search(value));
                  }
                });
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            FutureBuilder<List<BillPainter>>(
              future: _results,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const AppErrorState(
                    message: 'Painter load nahi huay.',
                  );
                }
                if (!snapshot.hasData) {
                  return const AppLoading();
                }
                final rows = snapshot.data!
                    .where((p) => !widget.excludedIds.contains(p.id))
                    .toList();
                if (rows.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.lg,
                    ),
                    child: Column(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: theme.colorScheme.primaryContainer,
                          child: Icon(
                            LucideIcons.userRound,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          _query.isEmpty
                              ? 'Koi painter available nahi'
                              : 'Painter nahi mila',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Naya painter add karein.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final painter in rows) ...[
                      Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: theme.colorScheme.primaryContainer,
                            child: Icon(
                              LucideIcons.userRound,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          title: Text(
                            painter.name,
                            style: theme.textTheme.titleSmall,
                          ),
                          subtitle: painter.phone.isEmpty
                              ? null
                              : Text(painter.phone),
                          trailing: const Icon(
                            LucideIcons.chevronRight,
                            size: 18,
                          ),
                          onTap: () {
                            FocusScope.of(context).unfocus();
                            setState(() => _selected = painter);
                          },
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                  ],
                );
              },
            ),
            AppButton(
              label: 'Naya Painter',
              icon: LucideIcons.plus,
              onPressed: () => setState(() {
                _new = true;
                _name.text = _query;
              }),
              fullWidth: true,
            ),
          ] else ...[
            if (_new) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Naya Painter',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _new = false),
                    child: const Text('Wapas'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              AppTextField(
                label: 'Painter ka naam',
                controller: _name,
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Naam zaroori hai.' : null,
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                label: 'Mobile (optional)',
                controller: _phone,
                keyboardType: TextInputType.phone,
                validator: (v) {
                  final p = (v ?? '').trim().replaceAll(RegExp(r'[\s-]'), '');
                  return p.isEmpty ||
                          RegExp(r'^(03\d{9}|\+923\d{9})$').hasMatch(p)
                      ? null
                      : 'Sahi mobile likhein.';
                },
              ),
            ] else
              Card(
                child: ListTile(
                  leading: const Icon(LucideIcons.userRound),
                  title: Text(_selected!.name),
                  subtitle: _selected!.phone.isEmpty
                      ? null
                      : Text(_selected!.phone),
                  trailing: IconButton(
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => setState(() => _selected = null),
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Raqam (Rs.)')),
                ButtonSegment(value: true, label: Text('Percentage (%)')),
              ],
              selected: {_percent},
              onSelectionChanged: (v) => setState(() {
                _percent = v.first;
                _amount.text = '0';
              }),
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              label: _percent ? 'Commission (%)' : 'Commission (Rs.)',
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              validator: (_) =>
                  _value == null ? 'Sahi commission likhein.' : null,
            ),
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Kul commission',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  Text(
                    'Rs. ${Money.format(_value ?? 0)}',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Add Karein',
              icon: LucideIcons.check,
              fullWidth: true,
              onPressed: _save,
            ),
          ],
        ],
      ),
    );
  }
}
