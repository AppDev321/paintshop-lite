import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/khata.dart';
import '../khata_error.dart';

class KhataPeopleList extends StatefulWidget {
  const KhataPeopleList({
    super.key,
    required this.initial,
    required this.painter,
    required this.load,
    required this.open,
  });
  final List<KhataPerson> initial;
  final Future<List<KhataPerson>> Function(int) load;
  final ValueChanged<KhataPerson> open;
  final bool painter;
  @override
  State<KhataPeopleList> createState() => _PeopleListState();
}

class _PeopleListState extends State<KhataPeopleList> {
  late final _rows = [...widget.initial];
  late bool _more = _rows.length == 40;
  bool _busy = false;
  Future<void> _next() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final rows = await widget.load(_rows.length);
      if (mounted) {
        setState(() {
          _rows.addAll(rows);
          _more = rows.length == 40;
        });
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, khataErrorMessage(error), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    itemCount: _rows.length + (_more ? 1 : 0),
    itemBuilder: (context, index) {
      if (index == _rows.length) {
        return TextButton(
          onPressed: _busy ? null : _next,
          child: const Text('Aur dekhein'),
        );
      }
      final p = _rows[index];
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final dueColor = p.balance > 0 ? colors.error : colors.primary;
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Card(
          margin: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => widget.open(p),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: colors.primaryContainer,
                        child: Icon(
                          widget.painter
                              ? LucideIcons.paintbrush
                              : LucideIcons.userRound,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              style: theme.textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (p.phone.isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.xs),
                              Row(
                                children: [
                                  Icon(
                                    LucideIcons.phone,
                                    size: 14,
                                    color: colors.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Expanded(
                                    child: Text(
                                      p.phone,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  const Divider(),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.painter ? 'Dena hai' : 'Baqi udhaar',
                              style: theme.textTheme.bodySmall,
                            ),
                            Text(
                              'Rs. ${Money.format(p.balance)}',
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: dueColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (p.advance > 0) ...[
                        const SizedBox(width: AppSpacing.sm),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('Advance', style: theme.textTheme.bodySmall),
                            Text(
                              'Rs. ${Money.format(p.advance)}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: colors.primary,
                              ),
                            ),
                          ],
                        ),
                      ] else
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xs,
                          ),
                          decoration: BoxDecoration(
                            color: p.balance > 0
                                ? colors.errorContainer
                                : colors.primaryContainer,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            p.balance > 0
                                ? (widget.painter ? 'Pending' : 'Udhaar')
                                : 'Clear',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: p.balance > 0
                                  ? colors.onErrorContainer
                                  : colors.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
