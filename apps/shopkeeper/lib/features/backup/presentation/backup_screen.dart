import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/shop_date_time.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_feedback.dart';
import '../data/local_backup_service.dart';
import '../../subscription/data/license_lifecycle_state.dart';
import '../../activation/data/shop_setup_service.dart';
import '../../subscription/domain/shop_license.dart';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key, this.recovery = false});
  final bool recovery;
  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;
  String? _message;
  bool _success = false;

  Future<void> _run({required bool restore, bool daily = false}) async {
    if (_busy) return;
    if (restore) {
      final confirmed = await showAppConfirmation(context,
        title: 'Backup restore karein?',
        message: 'Sirf isi offline-only shop ki backup file select karein. Pehle se mojood sales ya doosre records overwrite nahi honge.',
        confirmLabel: 'File select karein',
      );
      if (!confirmed || !mounted || _busy) return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final service = ref.read(localBackupProvider);
      final success = restore ? await service.restoreBackup() : await service.exportBackup(daily: daily);
      if (mounted) ref.invalidate(dailyBackupInfoProvider);
      if (!mounted || !success) return;
      if (restore) {
        showAppMessage(context, 'Backup kamyabi se restore ho gaya.', type: AppMessageType.success);
        context.go('/startup');
      } else {
        setState(() { _success = true; _message = 'Backup file save ho gayi. Isay mehfooz jagah par rakhein.'; });
      }
    } on BackupFailure catch (e) {
      if (mounted) setState(() { _success = false; _message = e.message; });
    } catch (_) {
      if (mounted) {
        setState(() { _success = false; _message = restore
        ? 'Backup restore nahi ho saka. File aur shop check karein. Mojooda records change nahi hue.'
        : 'Backup save nahi ho saka. Dobara koshish karein.'; });
      }
    } finally {
      if (mounted) {
        ref.invalidate(dailyBackupInfoProvider);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _chooseFolder() async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final service = ref.read(localBackupProvider);
      if (!await service.chooseDailyFolder()) return;
      if (mounted) ref.invalidate(dailyBackupInfoProvider);
      final saved = await service.exportBackup(daily: true);
      if (mounted && saved) setState(() { _success = true; _message = 'Daily backup tayyar hai.'; });
    } on BackupFailure catch (e) {
      if (mounted) setState(() { _success = false; _message = e.message; });
    } catch (_) {
      if (mounted) setState(() { _success = false; _message = 'Local folder select karein aur permission dein.'; });
    } finally {
      if (mounted) {
        ref.invalidate(dailyBackupInfoProvider);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _skipRecovery() async {
    if (_busy || !widget.recovery) return;
    final confirmed = await showAppConfirmation(
      context,
      title: 'Backup ke baghair shuru karein?',
      message: 'Purani sales aur hisaab is device par nahi honge. Naya hisaab khali shuru hoga. Naye records banane se pehle purani backup More > Backup & Restore se restore kar sakte hain.',
      confirmLabel: 'Naya hisaab shuru karein',
      cancelLabel: 'Backup restore karein',
    );
    if (!confirmed || !mounted || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      await ref.read(shopSetupProvider).startWithoutBackup();
      if (mounted) context.go('/startup');
    } catch (_) {
      if (mounted) {
        setState(() {
        _success = false;
        _message = 'Naya hisaab shuru nahi ho saka. License aur shop data check karein. Mojooda data delete nahi hua.';
      });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final verification = ref.watch(licenseLifecycleProvider);
    final onlineShop = verification?.license?.connectivityMode == ConnectivityMode.onlineOffline;
    final info = !widget.recovery && !onlineShop ? ref.watch(dailyBackupInfoProvider).asData?.value : null;
    final folder = info?.folder;
    final lastSaved = info?.lastSaved;
    final backupError = info?.error;
    final content = SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.recovery ? 'Purana local data restore karein' : 'Backup & Restore', style: theme.textTheme.headlineSmall),
                const SizedBox(height: AppSpacing.sm),
                Text(widget.recovery
                  ? 'Yeh offline-only shop hai. Cloud par purana hisaab mojood nahi hoga. Isi shop ki backup file select karein.'
                  : onlineShop
                  ? 'Yeh online + offline shop hai. Is shop ka purana data cloud sync se restore hota hai.'
                  : 'Offline-only shop ka tamam local hisaab mehfooz karein.',
                  style: theme.textTheme.bodyMedium),
                const SizedBox(height: AppSpacing.lg),
                if (!widget.recovery && !onlineShop) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          const Icon(LucideIcons.database, color: AppColors.primary),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(child: Text('Automatic daily backup', style: theme.textTheme.titleMedium)),
                        ]),
                        const SizedBox(height: AppSpacing.sm),
                        Text(info?.configured == true
                          ? 'Rozana isi file ko update kiya jayega, jab app khuli ho.'
                          : 'Ek dafa local folder select karein (misal: Documents/PaintShop/Backups).'),
                        if (info?.configured == true) ...[
                          const SizedBox(height: AppSpacing.md),
                          Text('Folder: $folder'),
                          const Text(LocalBackupService.dailyName),
                          const SizedBox(height: AppSpacing.sm),
                          Text('Aakhri backup: ${lastSaved == null ? "Abhi nahi bana" : shopDateTime(lastSaved)}'),
                          if (backupError != null) Text(backupError, style: const TextStyle(color: AppColors.errorText)),
                          const SizedBox(height: AppSpacing.md),
                          AppButton(label: 'Abhi backup update karein', fullWidth: true,
                            onPressed: _busy ? null : () => _run(restore: false, daily: true)),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                        AppButton(label: info?.configured == true ? 'Folder badlein' : 'Backup folder select karein',
                          fullWidth: true, style: info?.configured == true ? AppButtonStyle.secondary : AppButtonStyle.primary,
                          onPressed: _busy ? null : _chooseFolder),
                      ]),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _action(context, icon: LucideIcons.download, title: 'Extra backup file',
                    description: 'Doosri mehfooz jagah par alag manual copy save karein.',
                    button: 'Manual backup save karein', onPressed: _busy ? null : () => _run(restore: false)),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (!onlineShop)
                  _action(context, icon: LucideIcons.upload, title: 'Backup restore karein',
                  description: 'Isi shop ki backup file se data wapas hasil karein. Mojooda records overwrite nahi honge.',
                  button: 'Backup file select karein', onPressed: _busy ? null : () => _run(restore: true)),
                if (widget.recovery && !onlineShop) ...[
                  const SizedBox(height: AppSpacing.md),
                  AppButton(
                    label: 'Backup ke baghair shuru karein',
                    fullWidth: true,
                    style: AppButtonStyle.secondary,
                    onPressed: _busy ? null : _skipRecovery,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(color: AppColors.warningSurface, borderRadius: BorderRadius.circular(12)),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(LucideIcons.info, color: AppColors.warningText),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: Text('Backup mein private shop records hain. File kisi aur ko na dein. Mobile kharab hone ki surat mein file doosri mehfooz jagah par bhi rakhein.',
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.warningText))),
                  ]),
                ),
                if (_busy) ...[
                  const SizedBox(height: AppSpacing.lg),
                  const LinearProgressIndicator(),
                ],
                if (_message != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(_message!, style: TextStyle(color: _success ? AppColors.successText : AppColors.errorText)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return PopScope(canPop: !_busy, child: widget.recovery
      ? Scaffold(
          appBar: AppBar(
            title: const Text('Local recovery'),
            automaticallyImplyLeading: false,
            actions: [
              IconButton(
                tooltip: 'Backup ke baghair shuru karein',
                onPressed: _busy ? null : _skipRecovery,
                icon: const Icon(LucideIcons.x),
              ),
            ],
          ),
          body: content,
        )
      : content);
  }

  Widget _action(BuildContext context, {required IconData icon, required String title,
    required String description, required String button, required VoidCallback? onPressed}) => Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, color: AppColors.primary),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          ]),
          const SizedBox(height: AppSpacing.sm),
          Text(description),
          const SizedBox(height: AppSpacing.md),
          AppButton(label: button, fullWidth: true, onPressed: onPressed),
        ]),
      ),
    );
}
