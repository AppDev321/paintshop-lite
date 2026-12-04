import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../controllers/products_controller.dart';
import '../../models/product_item.dart';
import '../widgets/product_form.dart';
import '../widgets/product_list.dart';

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
                  : ProductList(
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
