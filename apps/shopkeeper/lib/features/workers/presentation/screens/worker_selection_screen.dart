import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../activation/data/shop_setup_service.dart';

class WorkerSelectionScreen extends ConsumerStatefulWidget {
  const WorkerSelectionScreen({super.key, required this.onSelected});

  final VoidCallback onSelected;

  @override
  ConsumerState<WorkerSelectionScreen> createState() =>
      _WorkerSelectionScreenState();
}

class _WorkerSelectionScreenState extends ConsumerState<WorkerSelectionScreen> {
  late Future<List<ShopWorker>> _workers;
  String? _savingId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _workers = ref.read(shopSetupProvider).loadWorkers();
  }

  Future<void> _select(String id) async {
    if (_savingId != null) return;
    setState(() {
      _savingId = id;
      _error = null;
    });
    try {
      await ref.read(shopSetupProvider).selectWorker(id);
      if (mounted) widget.onSelected();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Worker select nahi ho saka. Dobara koshish karein.',
        );
      }
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Worker Select Karein'),
      automaticallyImplyLeading: false,
    ),
    body: SafeArea(
      child: FutureBuilder<List<ShopWorker>>(
        future: _workers,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: AppButton(
                label: 'Dobara koshish karein',
                onPressed: () {
                  setState(
                    () => _workers = ref.read(shopSetupProvider).loadWorkers(),
                  );
                },
              ),
            );
          }
          final workers = snapshot.data;
          if (workers == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.xl),
                children: [
                  Text(
                    'Aaj kaam kaun kar raha hai?',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (workers.isEmpty)
                    const Text('Koi active worker nahi mila.'),
                  for (final worker in workers)
                    Card(
                      child: ListTile(
                        enabled: _savingId == null,
                        leading: Icon(
                          worker.role == 'owner'
                              ? Icons.storefront_outlined
                              : Icons.person_outline,
                        ),
                        title: Text(worker.name),
                        subtitle: Text(
                          worker.role == 'owner' ? 'Malik' : 'Worker',
                        ),
                        trailing: _savingId == worker.id
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.chevron_right),
                        onTap: _savingId == null
                            ? () => _select(worker.id)
                            : null,
                      ),
                    ),
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
