import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../theme/app_dimensions.dart';
import 'app_text_field.dart';

class AppSelectionOption {
  const AppSelectionOption(this.value, this.label, {this.subtitle});

  final String value;
  final String label;
  final String? subtitle;
}

class AppSelectionField extends StatelessWidget {
  const AppSelectionField({
    super.key,
    required this.label,
    required this.options,
    required this.onChanged,
    this.value,
    this.enabled = true,
  });

  final String label;
  final List<AppSelectionOption> options;
  final String? value;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final selected = options.where((option) => option.value == value);
    return _SelectionInput(
      label: label,
      text: selected.isEmpty ? null : selected.first.label,
      onTap: !enabled || options.isEmpty
          ? null
          : () async {
              final result = await _showSelection(context, label, options, {
                ?value,
              }, multiple: false);
              if (context.mounted && result != null && result.isNotEmpty) {
                onChanged(result.first);
              }
            },
    );
  }
}

class AppMultiSelectionField extends StatelessWidget {
  const AppMultiSelectionField({
    super.key,
    required this.label,
    required this.options,
    required this.values,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final List<AppSelectionOption> options;
  final Set<String> values;
  final ValueChanged<Set<String>> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final selected = options.where((option) => values.contains(option.value));
    final labels = selected.map((option) => option.label).toList();
    return _SelectionInput(
      label: label,
      text: labels.isEmpty
          ? null
          : labels.length <= 2
          ? labels.join(', ')
          : '${labels.length} select kiye gaye',
      onTap: !enabled || options.isEmpty
          ? null
          : () async {
              final result = await _showSelection(
                context,
                label,
                options,
                values,
                multiple: true,
              );
              if (context.mounted && result != null) {
                onChanged(result);
              }
            },
    );
  }
}

class _SelectionInput extends StatefulWidget {
  const _SelectionInput({
    required this.label,
    required this.text,
    required this.onTap,
  });

  final String label;
  final String? text;
  final VoidCallback? onTap;

  @override
  State<_SelectionInput> createState() => _SelectionInputState();
}

class _SelectionInputState extends State<_SelectionInput> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      enabled: widget.onTap != null,
      child: InkWell(
        onTap: widget.onTap,
        onFocusChange: (value) => setState(() => _focused = value),
        borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
        child: InputDecorator(
          isFocused: _focused,
          isEmpty: widget.text == null,
          decoration: InputDecoration(
            labelText: widget.label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            enabled: widget.onTap != null,
            suffixIcon: const Icon(Icons.arrow_drop_down),
          ),
          child: Text(
            widget.text ?? 'Select karein',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: widget.text == null
                  ? theme.colorScheme.onSurfaceVariant
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

Future<Set<String>?> _showSelection(
  BuildContext context,
  String title,
  List<AppSelectionOption> options,
  Set<String> values, {
  required bool multiple,
}) => showDialog<Set<String>>(
  context: context,
  builder: (_) => _SelectionDialog(
    title: title,
    options: options,
    values: values,
    multiple: multiple,
  ),
);

class _SelectionDialog extends StatefulWidget {
  const _SelectionDialog({
    required this.title,
    required this.options,
    required this.values,
    required this.multiple,
  });

  final String title;
  final List<AppSelectionOption> options;
  final Set<String> values;
  final bool multiple;

  @override
  State<_SelectionDialog> createState() => _SelectionDialogState();
}

class _SelectionDialogState extends State<_SelectionDialog> {
  late final Set<String> _selected = widget.values
      .where((value) => widget.options.any((option) => option.value == value))
      .toSet();
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = widget.options
        .where(
          (option) => '${option.label} ${option.subtitle ?? ''}'
              .toLowerCase()
              .contains(_search),
        )
        .toList();
    final showSearch = widget.options.length > 5;
    final height = MediaQuery.sizeOf(context).height;
    return AlertDialog(
      title: Text(widget.title),
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      content: SizedBox(
        width: 420,
        height: (height * .42)
            .clamp(120.0, showSearch ? 380.0 : 240.0)
            .toDouble(),
        child: Column(
          children: [
            if (showSearch) ...[
              AppTextField(
                label: 'Talash karein',
                prefixIcon: Icons.search,
                onChanged: (value) =>
                    setState(() => _search = value.trim().toLowerCase()),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            Expanded(
              child: filtered.isEmpty
                  ? const Center(child: Text('Koi option nahi mila.'))
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const Divider(),
                      itemBuilder: (context, index) {
                        final option = filtered[index];
                        final selected = _selected.contains(option.value);
                        void toggle() {
                          if (!widget.multiple) {
                            Navigator.pop(context, {option.value});
                            return;
                          }
                          setState(() {
                            if (selected) {
                              _selected.remove(option.value);
                            } else {
                              _selected.add(option.value);
                            }
                          });
                        }

                        if (widget.multiple) {
                          return CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: selected,
                            title: Text(option.label),
                            subtitle: option.subtitle == null
                                ? null
                                : Text(option.subtitle!),
                            onChanged: (_) => toggle(),
                          );
                        }
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            selected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            color: selected
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          title: Text(option.label),
                          subtitle: option.subtitle == null
                              ? null
                              : Text(option.subtitle!),
                          selected: selected,
                          onTap: toggle,
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Wapas'),
        ),
        if (widget.multiple)
          FilledButton(
            onPressed: () => Navigator.pop(context, Set<String>.of(_selected)),
            child: const Text('Select Karein'),
          ),
      ],
    );
  }
}
