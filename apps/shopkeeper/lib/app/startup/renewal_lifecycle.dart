import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/subscription/data/online_renewal_service.dart';
import '../router/app_router.dart';

class RenewalLifecycle extends ConsumerStatefulWidget {
  const RenewalLifecycle({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<RenewalLifecycle> createState() => _RenewalLifecycleState();
}

class _RenewalLifecycleState extends ConsumerState<RenewalLifecycle>
    with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  void _start() {
    _timer?.cancel();
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(minutes: 15), (_) {
      unawaited(_refresh());
    });
  }

  Future<void> _refresh() async {
    try {
      final renewed = await ref
          .read(onlineRenewalProvider)
          .refresh(automatic: true);
      if (mounted && renewed) ref.read(appRouterProvider).refresh();
    } catch (_) {
      // A failed online check must not interrupt offline work.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
