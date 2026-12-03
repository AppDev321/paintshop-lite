import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../billing/models/bill.dart';
import '../../../billing/presentation/widgets/sale_history_card.dart';

class ReturnBillPicker extends StatefulWidget {
  const ReturnBillPicker({super.key, required this.search});
  final Future<List<BillSummary>> Function(String) search;
  @override
  State<ReturnBillPicker> createState() => _ReturnBillPickerState();
}

class _ReturnBillPickerState extends State<ReturnBillPicker> {
  late Future<List<BillSummary>> _future = widget.search('');
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppTextField(
        label: 'Sale no., naam ya mobile',
        prefixIcon: LucideIcons.search,
        onChanged: (v) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 250), () {
            if (mounted) setState(() => _future = widget.search(v.trim()));
          });
        },
      ),
      const SizedBox(height: AppSpacing.md),
      FutureBuilder<List<BillSummary>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const AppLoading();
          }
          if (snapshot.hasError) {
            return const AppErrorState(message: 'Sales load nahi huin.');
          }
          final rows = snapshot.data ?? [];
          if (rows.isEmpty) {
            return const AppEmptyState(message: 'Koi sale nahi mili.');
          }
          return Column(
            children: [
              for (final b in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: SaleHistoryCard(
                    bill: b,
                    actionLabel: 'Bill select karein',
                    onTap: () => Navigator.pop(context, b),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}
