import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../models/product_item.dart';

class ProductList extends StatefulWidget {
  const ProductList({
    super.key,
    required this.initial,
    required this.load,
    required this.onEdit,
  });

  final List<ProductItem> initial;
  final Future<List<ProductItem>> Function(int) load;
  final ValueChanged<ProductItem>? onEdit;

  @override
  State<ProductList> createState() => _ProductListState();
}

class _ProductListState extends State<ProductList> {
  late final _items = [...widget.initial];
  late bool _more = _items.length == 40;
  bool _loading = false;
  bool _error = false;

  Future<void> _next() async {
    if (_loading || !_more) {
      return;
    }
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final items = await widget.load(_items.length);
      if (mounted) {
        setState(() {
          _items.addAll(items);
          _more = items.length == 40;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = true);
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView.separated(
    itemCount: _items.length + (_more ? 1 : 0),
    separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
    itemBuilder: (context, index) {
      if (index == _items.length) {
        return AppButton(
          label: _error ? 'Dobara koshish karein' : 'Aur dekhein',
          style: AppButtonStyle.text,
          loading: _loading,
          onPressed: _next,
        );
      }
      final product = _items[index];
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      return Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onEdit == null ? null : () => widget.onEdit!(product),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: colors.primaryContainer,
                  foregroundColor: colors.primary,
                  child: const Icon(Icons.inventory_2_outlined),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(product.name, style: theme.textTheme.titleMedium),
                      Text(
                        '${product.details}${product.active ? '' : ' · Band'}',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        product.rate == null
                            ? 'Rate darj nahi'
                            : 'Rs. ${Money.format(product.rate!)}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.onEdit != null)
                  Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
              ],
            ),
          ),
        ),
      );
    },
  );
}
