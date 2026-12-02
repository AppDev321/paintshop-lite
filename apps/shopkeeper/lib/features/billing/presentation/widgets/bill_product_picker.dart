import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../products/models/product_item.dart';

class BillProductPicker extends StatefulWidget {
  const BillProductPicker({super.key, required this.search});
  final Future<List<ProductItem>> Function(String) search;

  @override
  State<BillProductPicker> createState() => _BillProductPickerState();
}

class _BillProductPickerState extends State<BillProductPicker> {
  Timer? _timer;
  late Future<List<ProductItem>> _results;
  @override
  void initState() {
    super.initState();
    _results = widget.search('');
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _search(String value) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        setState(() => _results = widget.search(value));
      }
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppTextField(
        label: 'Maal talash karein',
        prefixIcon: LucideIcons.search,
        onChanged: _search,
      ),
      const SizedBox(height: AppSpacing.sm),
      FutureBuilder<List<ProductItem>>(
        future: _results,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const AppLoading();
          }
          if (snapshot.hasError) {
            return const AppErrorState(message: 'Maal load nahi hua.');
          }
          final rows = snapshot.data ?? [];
          if (rows.isEmpty) {
            return const AppEmptyState(message: 'Koi maal nahi mila.');
          }
          return Column(
            children: [
              for (final p in rows)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.name),
                  subtitle: Text(p.details),
                  trailing: Text(
                    p.rate == null
                        ? 'Rate nahi'
                        : 'Rs. ${Money.format(p.rate!)}',
                  ),
                  onTap: () => Navigator.pop(context, p),
                ),
            ],
          );
        },
      ),
    ],
  );
}
