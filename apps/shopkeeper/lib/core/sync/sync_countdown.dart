import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../utils/shop_date_time.dart';
import 'sync_status_provider.dart';

final _countdownTickProvider = StreamProvider.autoDispose<int>(
  (ref) => Stream.periodic(const Duration(seconds: 1), (tick) => tick),
);

class SyncCountdown extends ConsumerWidget {
  const SyncCountdown({super.key, this.detailed = false});

  final bool detailed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = ref.watch(nextAutoSyncProvider);
    if (next == null) return const SizedBox.shrink();
    ref.watch(_countdownTickProvider);
    final seconds = (next.difference(DateTime.now()).inMilliseconds / 1000)
        .ceil()
        .clamp(0, autoSyncInterval.inSeconds)
        .toInt();
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final remainder = (seconds % 60).toString().padLeft(2, '0');
    final label = seconds == 0
        ? 'Agla auto sync: abhi'
        : 'Agla auto sync: $minutes:$remainder baad';
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: AppColors.textSecondary,
    );
    if (!detailed) return Text(label, style: style);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            LucideIcons.clock,
            size: 20,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: style),
                Text(
                  shopDateTime(next.toUtc().toIso8601String()),
                  style: style,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
