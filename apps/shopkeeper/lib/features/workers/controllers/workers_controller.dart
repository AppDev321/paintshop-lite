import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/workers_repository.dart';
import '../models/worker_summary.dart';

class WorkersState {
  const WorkersState(this.workers, {this.busy = false});

  final List<WorkerSummary> workers;
  final bool busy;

  bool get isOwner => workers.any(
    (worker) => worker.selected && worker.isOwner,
  );
}

final workersControllerProvider =
    AsyncNotifierProvider.autoDispose<WorkersController, WorkersState>(
      WorkersController.new,
    );

class WorkersController extends AsyncNotifier<WorkersState> {
  WorkersRepository get _repository => ref.read(workersRepositoryProvider);

  @override
  Future<WorkersState> build() async {
    return WorkersState(await _repository.list());
  }

  Future<void> reload() async {
    if (state.asData?.value.busy == true) {
      return;
    }
    state = const AsyncLoading();
    final result = await AsyncValue.guard(build);
    if (ref.mounted) {
      state = result;
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    final previous = state.asData?.value;
    if (previous == null || previous.busy) {
      throw StateError('Pehle chal raha kaam mukammal hone dein.');
    }
    state = AsyncData(WorkersState(previous.workers, busy: true));
    try {
      await action();
    } catch (_) {
      if (ref.mounted) {
        state = AsyncData(previous);
      }
      rethrow;
    }
    if (ref.mounted) {
      final result = await AsyncValue.guard(build);
      if (ref.mounted) {
        state = result;
      }
    }
  }

  Future<void> add(WorkerDetails details) =>
      _run(() => _repository.add(details));

  Future<void> edit(String id, WorkerDetails details) =>
      _run(() => _repository.edit(id, details));

  Future<void> setActive(String id, bool active) =>
      _run(() => _repository.setActive(id, active));

  Future<void> select(String id) => _run(() => _repository.select(id));
}
