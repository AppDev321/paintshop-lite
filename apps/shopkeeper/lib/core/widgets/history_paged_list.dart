import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import 'app_widgets.dart';

class HistoryPagedList<T> extends StatefulWidget {
  const HistoryPagedList({
    super.key,
    required this.load,
    required this.pageSize,
    required this.itemBuilder,
    required this.emptyMessage,
    this.header,
  });

  final Future<List<T>> Function(int) load;
  final int pageSize;
  final Widget Function(BuildContext, T, T?) itemBuilder;
  final String emptyMessage;
  final Widget? header;

  @override
  State<HistoryPagedList<T>> createState() => _HistoryPagedListState<T>();
}

class _HistoryPagedListState<T> extends State<HistoryPagedList<T>> {
  int _page = 0;
  late Future<List<T>> _future = widget.load(0);

  void _go(int page) => setState(() {
    _page = page;
    _future = widget.load(page * widget.pageSize);
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<List<T>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const AppLoading();
      }
      if (snapshot.hasError) {
        return AppErrorState(message: 'Records load nahi huay.',
          onRetry: () => _go(_page));
      }
      final fetched = snapshot.data ?? <T>[];
      final more = fetched.length > widget.pageSize;
      final rows = fetched.take(widget.pageSize).toList(growable: false);
      final headerCount = widget.header == null ? 0 : 1;
      return Column(
        children: [
          Expanded(
            child: ListView.separated(
              key: ValueKey(_page),
              itemCount: headerCount + (rows.isEmpty ? 1 : rows.length),
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, index) {
                if (headerCount == 1 && index == 0) return widget.header!;
                final i = index - headerCount;
                if (rows.isEmpty) return AppEmptyState(message: widget.emptyMessage);
                return widget.itemBuilder(context, rows[i], i == 0 ? null : rows[i - 1]);
              },
            ),
          ),
          if (_page > 0 || more)
            Row(
              children: [
                Expanded(child: TextButton(
                  onPressed: _page > 0 ? () => _go(_page - 1) : null,
                  child: const Text('Pichla page'),
                )),
                Text('${_page + 1}'),
                Expanded(child: TextButton(
                  onPressed: more ? () => _go(_page + 1) : null,
                  child: const Text('Agla page'),
                )),
              ],
            ),
        ],
      );
    },
  );
}
