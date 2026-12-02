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
    return Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Band karein',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              if (showSearch) ...[
                AppTextField(
                  label: 'Talash karein',
                  prefixIcon: Icons.search,
                  onChanged: (value) => setState(() {
                    _search = value.trim().toLowerCase();
                  }),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .5,
                  ),
                  child: filtered.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: AppSpacing.xl,
                          ),
                          child: Text(
                            'Koi option nahi mila.',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView.separated(
                          primary: false,
                          shrinkWrap: true,
                          padding: EdgeInsets.zero,
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) =>
                              const Divider(height: 1),
                          itemBuilder: (context, index) => _SelectionTile(
                            option: filtered[index],
                            selected: _selected.contains(filtered[index].value),
                            multiple: widget.multiple,
                            onTap: () => _toggle(filtered[index]),
                          ),
                        ),
                ),
              ),
              if (widget.multiple) ...[
                const SizedBox(height: AppSpacing.md),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(
                    context,
                    Set<String>.of(_selected),
                  ),
                  icon: const Icon(Icons.check),
                  label: const Text('Select Karein'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _toggle(AppSelectionOption option) {
    if (!widget.multiple) {
      Navigator.pop(context, {option.value});
      return;
    }
    setState(() {
      if (_selected.contains(option.value)) {
        _selected.remove(option.value);
      } else {
        _selected.add(option.value);
      }
    });
  }
}

class _SelectionTile extends StatelessWidget {
  const _SelectionTile({
    required this.option,
    required this.selected,
    required this.multiple,
    required this.onTap,
  });

  final AppSelectionOption option;
  final bool selected;
  final bool multiple;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final icon = multiple
        ? (selected ? Icons.check_box : Icons.check_box_outline_blank)
        : (selected
              ? Icons.radio_button_checked
              : Icons.radio_button_unchecked);

    return Semantics(
      checked: selected,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
        ),
        horizontalTitleGap: AppSpacing.md,
        minLeadingWidth: AppDimensions.iconSize,
        leading: Icon(
          icon,
          color: selected ? colors.primary : colors.onSurfaceVariant,
        ),
        title: Text(option.label),
        subtitle: option.subtitle == null ? null : Text(option.subtitle!),
        selected: selected,
        selectedTileColor: colors.primary.withValues(alpha: .08),
        onTap: onTap,
      ),
    );
  }
}
