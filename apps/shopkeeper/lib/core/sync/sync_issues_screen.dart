import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import '../theme/app_spacing.dart';
import '../utils/shop_date_time.dart';
import '../utils/money.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_button.dart';
import '../widgets/app_states.dart';
import 'bill_sync_service.dart';
import 'sync_status_provider.dart';
import 'sync_issue_repository.dart';

class SyncIssuesScreen extends ConsumerStatefulWidget {
  const SyncIssuesScreen({super.key});

  @override
  ConsumerState<SyncIssuesScreen> createState() => _SyncIssuesScreenState();
}

class _SyncIssuesScreenState extends ConsumerState<SyncIssuesScreen> {
  final _rows = <Map<String, Object?>>[];
  bool _loading = false;
  bool _more = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = false;
      if (reset) {
        _rows.clear();
        _more = true;
      }
    });
    try {
      final rows = await ref
          .read(syncIssueRepositoryProvider)
          .list(offset: _rows.length);
      if (!mounted) return;
      setState(() {
        _rows.addAll(rows);
        _more = rows.length == 30;
      });
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _retry(Map<String, Object?> row) async {
    if (_loading || row['status'] != 'failed') return;
    setState(() => _loading = true);
    try {
      await ref.read(syncIssueRepositoryProvider).makeRetryable(row['id']);
      if (!mounted) return;
      await ref.read(billSyncServiceProvider).syncPendingBills(manual: true);
      if (mounted) ref.invalidate(syncStatusProvider);
    } catch (_) {
      if (mounted) showAppMessage(context, 'Sync nahi ho saka.', isError: true);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        await _load(reset: true);
      }
    }
  }

  Future<void> _acceptCloud(Map<String,Object?> row) async {
    if(_loading) return;
    setState(()=>_loading=true);
    try {
      final service=ref.read(billSyncServiceProvider);
      final preview=await service.cloudConflictPreview(row['id'] as String);
      if(!mounted) return;
      if(preview==null) {
        showAppMessage(context,'Pehle sync karein ya admin se record check karwayein.',isError:true);
        return;
      }
      final before=Map<String,String>.from(preview['before'] as Map);
      final after=Map<String,String>.from(preview['after'] as Map);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => _CloudReviewDialog(
          title: row['bill_number'] == null
              ? _operationLabel(row['operation_type'])
              : 'Bill #${row['bill_number']}',
          before: before,
          after: after,
          financialDifference: _financialDifference,
        ),
      );
      if(confirmed!=true||!mounted) return;
      await service.acceptCloudConflict(preview);
      if(!mounted) return;
      ref.invalidate(syncStatusProvider);
      showAppMessage(context,'Cloud ka hisaab mehfooz ho gaya.');
    } catch (_) {
      if(mounted) showAppMessage(context,'Record resolve nahi hua. Pehle sync karein ya linked records admin se check karwayein.',isError:true);
    } finally {
      if(mounted) {
        setState(()=>_loading=false);
        await _load(reset:true);
      }
    }
  }

  String _financialDifference(String local,String cloud) {
    int parse(String value) {
      final amount=value.substring(4);
      return amount.startsWith('-')?-Money.parse(amount.substring(1)):Money.parse(amount);
    }
    try {
      final diff=parse(cloud)-parse(local);
      return diff==0?'Farq nahi':'Farq: Rs. ${Money.format(diff.abs())} ${diff<0?"kam":"zyada"}';
    } on FormatException {
      return 'Raqam mein tabdeeli';
    }
  }

  String _reason(Map<String, Object?> row) {
    final error = row['last_error']?.toString() ?? '';
    if (error.startsWith('PAYLOAD_')) {
      return 'Sync record ki format durust nahi. Admin se rabta karein.';
    }
    if (error.contains('VERSION_CONFLICT')) {
      return 'Record doosri device par badal chuka hai.';
    }
    if (error.contains('BALANCE_CONFLICT')) {
      return 'Baqaya raqam cloud se match nahi karti.';
    }
    if (error.contains('DUPLICATE')) {
      return 'Is jaisa record pehle se mojood hai.';
    }
    if (row['status'] == 'failed') {
      final valid =
          error.length <= 40 &&
          [
            'SERVER_',
            'PAYLOAD_',
            'REQUEST_',
            'RESPONSE_',
          ].any(error.startsWith) &&
          !RegExp(r'[^A-Za-z0-9_]').hasMatch(error);
      final diagnostic = valid ? ' ($error)' : '';
      return 'Sync request fail hui.$diagnostic';
    }
    return 'Record ko admin se check karwayein.';
  }

  String _operationLabel(Object? type) => switch (type) {
    'confirm_bill' => 'Naya bill',
    'correct_bill' => 'Bill ki correction',
    'cancel_bill' => 'Bill cancel',
    'create_return' => 'Maal wapsi',
    'create_expense' => 'Naya kharcha',
    'edit_expense' => 'Kharchay ki correction',
    'create_customer' => 'Naya customer',
    'edit_customer' => 'Customer ki tabdeeli',
    'recover_customer' => 'Customer se wasooli',
    'add_previous_due' => 'Pichla udhar',
    'create_painter' => 'Naya painter',
    'edit_painter' => 'Painter ki tabdeeli',
    'pay_painter' => 'Painter ko payment',
    'create_worker' => 'Naya worker',
    'edit_worker' => 'Worker ki tabdeeli',
    'worker_status' => 'Worker ki haalat',
    'create_product' => 'Naya product',
    'edit_product' => 'Product ki tabdeeli',
    _ => type?.toString().replaceAll('_', ' ') ?? 'Sync record',
  };

  String? _value(Map<String, Object?> row, String key) {
    final value = row[key]?.toString().trim();
    return value == null || value.isEmpty ? null : value;
  }

  Widget _issueCard(Map<String, Object?> row) {
    final theme = Theme.of(context);
    final bill = _value(row, 'bill_number');
    final name = _value(row, 'customer_name') ?? _value(row, 'record_name');
    final expense = _value(row, 'expense_description');
    final operation = _operationLabel(row['operation_type']);
    final isConflict = row['status'] == 'conflict';
    final hasCloudBill = isConflict && row['cloud_bill_total'] is int;
    final canAcceptRecord = isConflict && supportsCloudConflict(row['operation_type']);
    final local = row['bill_total'];
    final cloud = row['cloud_bill_total'];
    final diff = row['bill_difference'];
    final timestamp = shopDateTime(row['created_at']?.toString());
    String money(Object? amount) => amount is int ? 'Rs. ${Money.format(amount)}' : '—';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SyncIcon(
                  icon: isConflict ? LucideIcons.triangleAlert : LucideIcons.refreshCw,
                  color: isConflict ? AppColors.errorText : AppColors.warningText,
                  background: isConflict ? AppColors.errorSurface : AppColors.warningSurface,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(bill == null ? operation : 'Bill #$bill',
                        style: theme.textTheme.titleMedium),
                      if (bill != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(operation, style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                _IssueChip(
                  label: isConflict ? 'Record ka masla' : 'Sync fail',
                  color: isConflict ? AppColors.errorText : AppColors.warningText,
                  background: isConflict ? AppColors.errorSurface : AppColors.warningSurface,
                ),
                if (hasCloudBill)
                  const _IssueChip(label: 'Cloud hold par',
                    color: AppColors.warningText, background: AppColors.warningSurface),
                if (row['cloud_bill_status'] == 'cancelled')
                  const _IssueChip(label: 'Cloud bill cancel',
                    color: AppColors.errorText, background: AppColors.errorSurface),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(_reason(row), style: theme.textTheme.bodyMedium),
            if (name != null || expense != null) ...[
              const SizedBox(height: AppSpacing.sm),
              if (name != null) Text('Naam: $name'),
              if (expense != null) Text('Kharcha: $expense'),
            ],
            if (row['record_amount'] is int) ...[
              const SizedBox(height: AppSpacing.sm),
              _ValuePanel(label: 'Is device ki raqam',
                value: money(row['record_amount']), emphasized: true),
            ],
            if (local is int) ...[
              const SizedBox(height: AppSpacing.lg),
              _ValuePair(
                localLabel: 'Is device ka bill',
                cloudLabel: 'Cloud ka bill',
                local: money(local),
                cloud: money(cloud),
                emphasized: true,
              ),
              const SizedBox(height: AppSpacing.sm),
              _ComparisonLine(
                label: 'Discount',
                local: money(row['bill_discount']),
                cloud: money(row['cloud_bill_discount']),
              ),
              if (row['bill_paid'] is int) ...[
                const SizedBox(height: AppSpacing.sm),
                Text('Is device par wasooli: ${money(row['bill_paid'])}',
                  style: theme.textTheme.titleSmall),
              ],
            ],
            if (hasCloudBill && diff is int) ...[
              const SizedBox(height: AppSpacing.md),
              _SyncNotice(
                icon: LucideIcons.triangleAlert,
                title: 'Bill ka farq: ${money(diff.abs())}',
                message: diff == 0
                    ? 'Bill ki raqam barabar hai. Baqi tafseel check karein.'
                    : 'Cloud bill is device se ${diff > 0 ? "kam" : "zyada"} hai.',
                color: AppColors.warningText,
                background: AppColors.warningSurface,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text('Yeh aakhri mehfooz cloud record hai. Latest hisaab accept se pehle check hoga.',
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary)),
              Text('Is device ka version: ${row['bill_version']}  •  Cloud: ${row['cloud_bill_version']}',
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary)),
            ] else if (isConflict) ...[
              const SizedBox(height: AppSpacing.sm),
              Text('Latest cloud tafseel hisaab dekhne par load hogi.',
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary)),
            ],
            if (bill == null && name == null && expense == null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text('Ref: ${row['entity_id']}',
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary)),
            ],
            const SizedBox(height: AppSpacing.md),
            const Divider(),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                const Icon(LucideIcons.clock, size: AppDimensions.smallIconSize,
                  color: AppColors.textSecondary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(timestamp,
                  style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary))),
              ],
            ),
            if (canAcceptRecord || !isConflict) ...[
              const SizedBox(height: AppSpacing.md),
              AppButton(
                label: isConflict ? 'Cloud ka hisaab dekhein' : 'Dobara sync karein',
                icon: isConflict ? LucideIcons.cloud : LucideIcons.refreshCw,
                fullWidth: true,
                onPressed: _loading ? null : () {
                  if (isConflict) {
                    _acceptCloud(row);
                  } else {
                    _retry(row);
                  }
                },
              ),
            ],
            if (isConflict) ...[
              const SizedBox(height: AppSpacing.sm),
              Text('Agar asal hisaab match nahi karta to admin se check karwayein.',
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary)),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sync masail')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.lg),
            itemCount: _rows.length + 2,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _SyncNotice(
                      icon: LucideIcons.cloud,
                      title: 'Aap ka local data mehfooz hai',
                      message: 'Baqi records sync ho sakte hain. Maslay wala record check karein.',
                      color: AppColors.primary,
                      background: AppColors.primaryLight,
                    ),
                    if (_loading) ...[
                      const SizedBox(height: AppSpacing.md),
                      const LinearProgressIndicator(),
                    ],
                  ],
                );
              }
              if (index == _rows.length + 1) {
                if (_loading) {
                  return const Padding(
                    padding: EdgeInsets.all(AppSpacing.lg),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (_error) {
                  return AppErrorState(message: 'Sync masail load nahi huay.',
                    onRetry: () => _load(reset: true));
                }
                if (_rows.isEmpty) {
                  return const AppEmptyState(
                    message: 'Koi sync masla nahi',
                    description: 'Abhi kisi record ko check karne ki zaroorat nahi.',
                    icon: LucideIcons.check,
                    iconColor: AppColors.successText,
                  );
                }
                return AppButton(
                  label: _more ? 'Mazeed dekhein' : 'Dobara load karein',
                  icon: _more ? LucideIcons.chevronRight : LucideIcons.refreshCw,
                  style: AppButtonStyle.secondary,
                  fullWidth: true,
                  onPressed: _more ? () => _load() : () => _load(reset: true),
                );
              }
              return _issueCard(_rows[index - 1]);
            },
          ),
        ),
      ),
    ),
  );
}

class _CloudReviewDialog extends StatelessWidget {
  const _CloudReviewDialog({
    required this.title,
    required this.before,
    required this.after,
    required this.financialDifference,
  });

  final String title;
  final Map<String, String> before, after;
  final String Function(String, String) financialDifference;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labels = {...before.keys, ...after.keys};
    final changed = labels.where((label) => before[label] != after[label]).toList();
    final unchanged = labels.where((label) => before[label] == after[label]).toList();

    Widget comparison(String label) {
      final local = before[label] ?? '—';
      final cloud = after[label] ?? '—';
      final money = local.startsWith('Rs. ') && cloud.startsWith('Rs. ');
      final different = local != cloud;
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: _ComparisonLine(
          label: label, local: local, cloud: cloud,
          difference: different && money ? financialDifference(local, cloud) : null,
          changed: different,
        ),
      );
    }

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xl),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _IssueChip(label: 'Tasdeeq zaroori hai',
            color: AppColors.warningText, background: AppColors.warningSurface),
          const SizedBox(height: AppSpacing.sm),
          const Text('Cloud ka hisaab accept karein?'),
          const SizedBox(height: AppSpacing.xs),
          Text(title, style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary)),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _SyncNotice(
                icon: LucideIcons.triangleAlert,
                title: 'Accept se pehle asal hisaab check karein',
                message: 'Local tabdeeliyan cloud se replace hongi. Koi nayi payment ya refund khud se nahi banega.',
                color: AppColors.warningText,
                background: AppColors.warningSurface,
              ),
              const SizedBox(height: AppSpacing.lg),
              if (changed.isNotEmpty) ...[
                Text('Hisaab mein tabdeeliyan', style: theme.textTheme.titleMedium),
                const SizedBox(height: AppSpacing.md),
                for (final label in changed) comparison(label),
              ],
              if (unchanged.isNotEmpty) ...[
                if (changed.isNotEmpty) const Divider(),
                const SizedBox(height: AppSpacing.sm),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  title: Text('Baqi tafseel (farq nahi)', style: theme.textTheme.titleSmall),
                  subtitle: Text('${unchanged.length} entries',
                    style: theme.textTheme.bodySmall),
                  children: [for (final label in unchanged) comparison(label)],
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              const _SyncNotice(
                icon: LucideIcons.circleAlert,
                title: 'Zaroori hidayat',
                message: 'Agar asal sale, wasooli, payment, kharcha ya maal wapsi cloud se match nahi karti to Cancel karein. Purani tafseel audit mein mehfooz rahegi.',
                color: AppColors.errorText,
                background: AppColors.errorSurface,
              ),
            ],
          ),
        ),
      ),
      actions: [
        AppButton(label: 'Cancel', style: AppButtonStyle.secondary,
          onPressed: () => Navigator.of(context).pop(false)),
        AppButton(label: 'Accept Cloud', icon: LucideIcons.check,
          onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
  }
}

class _IssueChip extends StatelessWidget {
  const _IssueChip({required this.label, required this.color, required this.background});
  final String label;
  final Color color, background;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: background,
      borderRadius: BorderRadius.circular(AppDimensions.radius)),
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
    child: Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
  );
}

class _SyncIcon extends StatelessWidget {
  const _SyncIcon({required this.icon, required this.color, required this.background});
  final IconData icon;
  final Color color, background;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.sm),
    decoration: BoxDecoration(color: background,
      borderRadius: BorderRadius.circular(AppDimensions.inputRadius)),
    child: Icon(icon, color: color, size: AppDimensions.iconSize),
  );
}

class _SyncNotice extends StatelessWidget {
  const _SyncNotice({required this.icon, required this.title, required this.message,
    required this.color, required this.background});
  final IconData icon;
  final String title, message;
  final Color color, background;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(color: background,
      borderRadius: BorderRadius.circular(AppDimensions.radius)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: AppDimensions.smallIconSize),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color)),
            const SizedBox(height: AppSpacing.xs),
            Text(message, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color)),
          ],
        )),
      ],
    ),
  );
}

class _ComparisonLine extends StatelessWidget {
  const _ComparisonLine({required this.label, required this.local, required this.cloud,
    this.changed = false, this.difference});
  final String label, local, cloud;
  final bool changed;
  final String? difference;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: AppSpacing.xs),
      _ValuePair(local: local, cloud: cloud, emphasized: changed,
        localLabel: 'Is device', cloudLabel: 'Cloud'),
      if (difference != null) ...[
        const SizedBox(height: AppSpacing.xs),
        Align(
          alignment: Alignment.centerLeft,
          child: _IssueChip(label: difference!, color: AppColors.warningText,
            background: AppColors.warningSurface),
        ),
      ],
    ],
  );
}

class _ValuePair extends StatelessWidget {
  const _ValuePair({required this.local, required this.cloud,
    required this.localLabel, required this.cloudLabel, this.emphasized = false});
  final String local, cloud, localLabel, cloudLabel;
  final bool emphasized;
  @override
  Widget build(BuildContext context) {
    final first = _ValuePanel(label: localLabel, value: local, emphasized: emphasized);
    final second = _ValuePanel(label: cloudLabel, value: cloud, cloud: true, emphasized: emphasized);
    return LayoutBuilder(builder: (context, constraints) {
      final narrow = constraints.maxWidth < 280 ||
          MediaQuery.textScalerOf(context).scale(14) > 19 ||
          local.contains('\n') || cloud.contains('\n');
      if (narrow) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: AppSpacing.xs), second],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: second),
        ],
      );
    });
  }
}

class _ValuePanel extends StatelessWidget {
  const _ValuePanel({required this.label, required this.value,
    this.cloud = false, this.emphasized = false});
  final String label, value;
  final bool cloud, emphasized;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: cloud ? AppColors.primaryLight : AppColors.background,
        borderRadius: BorderRadius.circular(AppDimensions.inputRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall?.copyWith(
            color: cloud ? AppColors.primary : AppColors.textSecondary)),
          const SizedBox(height: AppSpacing.xs),
          Text(value, style: (emphasized ? theme.textTheme.titleMedium : theme.textTheme.bodyMedium)
            ?.copyWith(color: cloud ? AppColors.primary : AppColors.textPrimary)),
        ],
      ),
    );
  }
}
