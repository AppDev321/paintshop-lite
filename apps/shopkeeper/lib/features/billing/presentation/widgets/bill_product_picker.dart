import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../products/models/product_item.dart';
import '../../../products/presentation/widgets/product_form.dart';
import '../../controllers/billing_controller.dart';

class BillProductPicker extends StatefulWidget {
  const BillProductPicker({
    super.key,
    required this.search,
    required this.create,
  });

  final Future<List<ProductItem>> Function(String) search;
  final Future<void> Function(ProductInput) create;

  @override
  State<BillProductPicker> createState() => _BillProductPickerState();
}

class _BillProductPickerState extends State<BillProductPicker> {
  final _searchController = TextEditingController();
  Timer? _timer;
  late Future<List<ProductItem>> _results = widget.search('');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _timer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _refresh(String value) {
    final result = widget.search(value.trim());
    setState(() {
      _results = result;
      _error = null;
    });
  }

  void _search(String value) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        _refresh(value);
      }
    });
  }

  Future<void> _create() async {
    if (_busy) {
      return;
    }
    _timer?.cancel();
    FocusScope.of(context).unfocus();
    final input = await showAppBottomSheet<ProductInput>(
      context,
      title: 'Naya Maal',
      builder: (_) => ProductForm(initialName: _searchController.text.trim()),
    );
    if (!mounted || input == null) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.create(input);
      if (!mounted) {
        return;
      }
      _searchController.text = input.name.trim();
      _refresh(_searchController.text);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = BillingController.errorMessage(error);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          label: 'Maal talash karein',
          controller: _searchController,
          prefixIcon: LucideIcons.search,
          onChanged: _search,
          suffix: IconButton(
            tooltip: 'Search clear karein',
            icon: const Icon(LucideIcons.x),
            onPressed: () {
              _timer?.cancel();
              _searchController.clear();
              _refresh('');
            },
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Naya Maal Add Karein',
          style: AppButtonStyle.secondary,
          icon: LucideIcons.plus,
          fullWidth: true,
          loading: _busy,
          onPressed: _busy ? null : _create,
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(_error!, style: TextStyle(color: colors.error)),
        ],
        const SizedBox(height: AppSpacing.md),
        FutureBuilder<List<ProductItem>>(
          future: _results,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const AppLoading();
            }
            if (snapshot.hasError) {
              return AppErrorState(
                message: 'Maal load nahi hua.',
                onRetry: () => _refresh(_searchController.text),
              );
            }
            final rows = snapshot.data ?? [];
            if (rows.isEmpty) {
              return const AppEmptyState(
                message: 'Maal nahi mila. Naya maal add karein.',
                icon: LucideIcons.package,
              );
            }
            return Column(
              children: [
                for (final product in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Card(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: _busy
                            ? null
                            : () => Navigator.pop(context, product),
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Row(
                            children: [
                              Icon(LucideIcons.package, color: colors.primary),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      product.name,
                                      style: theme.textTheme.titleMedium,
                                    ),
                                    if (product.details.isNotEmpty)
                                      Text(
                                        product.details,
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      product.rate == null
                                          ? 'Rate darj nahi'
                                          : 'Rs. ${Money.format(product.rate!)}',
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            color: colors.primary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Icon(
                                LucideIcons.chevronRight,
                                color: colors.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
