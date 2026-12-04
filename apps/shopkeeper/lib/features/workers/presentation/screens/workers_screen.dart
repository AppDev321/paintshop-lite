import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../subscription/data/license_write_guard.dart';
import '../../controllers/workers_controller.dart';
import '../../models/worker_summary.dart';
import '../widgets/worker_card.dart';
import '../widgets/worker_form.dart';

class WorkersScreen extends ConsumerWidget {
  const WorkersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(workersControllerProvider);
    final controller = ref.read(workersControllerProvider.notifier);
    return state.when(
      loading: () => const AppLoading(),
      error: (_, _) => AppErrorState(
        message: 'Workers load nahi huay.',
        onRetry: controller.reload,
      ),
      data: (data) => _WorkersContent(state: data, controller: controller),
    );
  }
}

class _WorkersContent extends StatelessWidget {
  const _WorkersContent({required this.state, required this.controller});

  final WorkersState state;
  final WorkersController controller;

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await runAppProgress<bool>(
        context,
        message: 'Save ho raha hai...',
        action: () async {
          await action();
          return true;
        },
      );
      if (context.mounted) {
        showAppMessage(
          context,
          'Record save ho gaya.',
          type: AppMessageType.success,
        );
      }
    } catch (error) {
      if (context.mounted) {
        final message = switch (error) {
          LicenseWriteDenied e => e.message,
          FormatException e => e.message,
          StateError e => e.message.toString(),
          _ => 'Record save nahi ho saka.',
        };
        showAppMessage(context, message, type: AppMessageType.error);
      }
    }
  }

  Future<void> _edit(BuildContext context, [WorkerSummary? worker]) async {
    final result = await showAppBottomSheet<WorkerDetails>(
      context,
      title: worker == null ? 'Naya Worker' : 'Worker Edit Karein',
      builder: (_) => WorkerForm(worker: worker),
    );
    if (result != null && context.mounted) {
      await _run(
        context,
        () => worker == null
            ? controller.add(result)
            : controller.edit(worker.id, result),
      );
    }
  }

  Future<void> _action(
    BuildContext context,
    WorkerSummary worker,
    WorkerAction action,
  ) async {
    switch (action) {
      case WorkerAction.select:
        await _run(context, () => controller.select(worker.id));
      case WorkerAction.edit:
        await _edit(context, worker);
      case WorkerAction.toggleStatus:
        final confirmed = await showAppConfirmation(
          context,
          title: worker.active
              ? 'Worker band karein?'
              : 'Worker active karein?',
          message: worker.active
              ? 'Worker naye bills ke liye select nahi hoga. Purane bills mehfooz rahenge.'
              : 'Worker dobara bills ke liye select ho sakega.',
          destructive: worker.active,
        );
        if (confirmed && context.mounted) {
          await _run(
            context,
            () => controller.setActive(worker.id, !worker.active),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    padding: const EdgeInsets.all(AppSpacing.lg),
    itemCount: state.workers.length + 1,
    itemBuilder: (_, index) {
      if (index == 0) {
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: AppButton(
            label: 'Naya Worker',
            icon: Icons.person_add_outlined,
            fullWidth: true,
            onPressed: state.busy || !state.isOwner
                ? null
                : () => _edit(context),
          ),
        );
      }
      final worker = state.workers[index - 1];
      return WorkerCard(
        worker: worker,
        canManage: state.isOwner,
        busy: state.busy,
        onAction: (action) => _action(context, worker, action),
      );
    },
  );
}
