import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/products_controller.dart';
import '../../models/product_item.dart';
import '../widgets/product_form.dart';

class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key});

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  Timer? _debounce;
  bool _saving = false;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _search(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        ref.read(productsSearchProvider.notifier).update(value.trim());
      }
    });
  }

  Future<void> _edit([ProductItem? product]) async {
    final input = await showAppBottomSheet<ProductInput>(
      context,
      title: product == null ? 'Naya Maal' : 'Maal Edit Karein',
      builder: (_) => ProductForm(product: product),
    );
    if (input == null || !mounted || _saving) {
      return;
    }
    setState(() => _saving = true);
    try {
      final controller = ref.read(productsControllerProvider.notifier);
      await runAppProgress<bool>(
        context,
        message: 'Save ho raha hai...',
        action: () async {
          await controller.save(input, id: product?.id);
          return true;
        },
      );
      if (mounted) {
        showAppMessage(
          context,
          'Maal save ho gaya.',
          type: AppMessageType.success,
        );
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(
          context,
          ProductsController.errorMessage(error),
          type: AppMessageType.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(productsControllerProvider);
    final query = ref.watch(productsSearchProvider);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        children: [
          AppTextField(
            label: 'Maal talash karein',
            prefixIcon: Icons.search,
            onChanged: _search,
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: 'Naya Maal',
            icon: Icons.add,
            fullWidth: true,
            onPressed: _saving ? null : () => _edit(),
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: state.when(
              loading: () => const AppLoading(),
              error: (_, _) => AppErrorState(
                message: 'Maal load nahi hua.',
                onRetry: () => ref.invalidate(productsControllerProvider),
              ),
              data: (items) => items.isEmpty
                  ? const AppEmptyState(message: 'Koi maal nahi mila.')
                  : _ProductList(
                      key: ObjectKey(items),
                      initial: items,
                      load: (offset) => ref
                          .read(productsControllerProvider.notifier)
                          .next(query, offset),
                      onEdit: _saving ? null : (product) => _edit(product),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductList extends StatefulWidget {
  const _ProductList({
    super.key,
    required this.initial,
    required this.load,
    required this.onEdit,
  });

  final List<ProductItem> initial;
  final Future<List<ProductItem>> Function(int) load;
  final ValueChanged<ProductItem>? onEdit;

  @override
  State<_ProductList> createState() => _ProductListState();
}

class _ProductListState extends State<_ProductList> {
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
