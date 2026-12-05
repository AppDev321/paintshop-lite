import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../utils/shop_date_time.dart';
import '../utils/money.dart';
import '../widgets/app_feedback.dart';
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

  Future<void> _acceptCloud(Map<String, Object?> row) async {
    if (_loading) return;
    final local = row['bill_total'] as int;
    final cloud = row['cloud_bill_total'] as int;
    setState(() => _loading = true);
    Map<String, int>? preview;
    try {
      preview = await ref.read(syncIssueRepositoryProvider)
          .cashAcceptancePreview(row['id'] as String);
    } catch (_) {
      if (mounted) showAppMessage(context, 'Bill ki tafseel load nahi hui.', isError: true);
      return;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    if (!mounted) return;
    final data = preview;
    if (data == null || data['local_total'] != local || data['cloud_total'] != cloud ||
        data['local_discount'] != row['bill_discount'] ||
        data['cloud_discount'] != row['cloud_bill_discount']) {
      showAppMessage(context, 'Pehle sync karein ya admin se bill check karwayein.', isError: true);
      return;
    }
    String rs(int amount) => 'Rs. ${Money.format(amount)}';
    final difference = cloud - local;
    final daySales = data['date_net_sales']!;
    final saleEffect = difference == 0 ? 'Sale ki raqam mein farq nahi hoga.' :
        'Sale ${rs(difference.abs())} ${difference < 0 ? "kam" : "zyada"} hogi.';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cloud ka hisaab accept karein?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Bill #${row['bill_number']}', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: AppSpacing.sm),
              for (final entry in [
                ('Maal ki raqam', data['local_subtotal']!, data['cloud_subtotal']!),
                ('Discount', data['local_discount']!, data['cloud_discount']!),
                ('Bill total', local, cloud),
                ('Wasooli', data['original_receipt']! + data['local_extra']!,
                  data['original_receipt']! + data['cloud_extra']!),
                ('Udhar', 0, 0),
                ('Commission', 0, 0),
              ]) ...[
                Text(entry.$1, style: Theme.of(context).textTheme.labelLarge),
                Text('Is device: ${rs(entry.$2)}   |   Cloud: ${rs(entry.$3)}'),
                const SizedBox(height: AppSpacing.sm),
              ],
              const Divider(),
              Text(saleEffect, style: Theme.of(context).textTheme.titleSmall),
              Text('Bill ki tareekh ki net sale: ${rs(daySales)} se ${rs(daySales + difference)}'),
              const SizedBox(height: AppSpacing.sm),
              Text('Is device ki ${rs(data['local_extra']!)} wali izafi wasooli ki entry replace hogi.'),
              const Text(
                'Sirf tab Accept karein jab cloud ka maal aur wasooli sahi hon '
                'aur is device ki izafi raqam asal mein receive na hui ho. '
                'Koi nayi payment ya refund nahi banega. Purani tafseel audit mein rahegi.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Accept')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _loading = true);
    try {
      await ref.read(billSyncServiceProvider).acceptCloudCashCorrection(
        operationId: row['id'] as String,
        localTotal: local,
        cloudTotal: cloud,
        cloudVersion: row['cloud_bill_version'] as int,
      );
      if (!mounted) return;
      ref.invalidate(syncStatusProvider);
      showAppMessage(context, 'Cloud ka hisaab mehfooz ho gaya.');
    } catch (_) {
      if (mounted) showAppMessage(context,
        'Hisaab resolve nahi hua. Pehle sync karein ya admin se check karwayein.',
        isError: true);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        await _load(reset: true);
      }
    }
  }

  Future<void> _acceptRecord(Map<String, Object?> row) async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final service = ref.read(billSyncServiceProvider);
      final preview = await service.recordCloudPreview(row['id'] as String);
      if (!mounted) return;
      if (preview == null) {
        showAppMessage(context, 'Pehle sync karein. Agar masla baqi ho to admin se check karwayein.', isError: true);
        return;
      }
      final local = Map<String, dynamic>.from(preview['local'] as Map);
      final cloud = Map<String, dynamic>.from(preview['cloud'] as Map);
      final expense = preview['table'] == 'expenses';
      final worker = preview['table'] == 'workers';
      String value(Object? v) => v == null || v.toString().trim().isEmpty ? '—' : v.toString();
      String active(bool v) => v ? 'Chalu' : 'Band';
      final fields = <(String, String, String)>[
        if (expense) ...[
          ('Kharcha', value(local['description']), value(cloud['description'])),
          ('Raqam', 'Rs. ${Money.format(local['amount'] as int)}', 'Rs. ${Money.format(cloud['amount'] as int)}'),
          ('Tareekh', value(local['business_date']), value(cloud['business_date'])),
        ] else ...[
          ('Naam', value(local['name']), value(cloud['name'])),
          ('Phone', value(local['phone']), value(cloud['phone'])),
          ('Haalat', active(worker ? local['status'] == 'active' : local['is_active'] == 1 || local['is_active'] == true),
            active(cloud['is_active'] == true)),
        ],
      ];
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Cloud ka hisaab accept karein?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final field in fields) ...[
                  Text(field.$1, style: Theme.of(context).textTheme.labelLarge),
                  Text('Is device: ${field.$2}'),
                  Text('Cloud: ${field.$3}'),
                  const SizedBox(height: AppSpacing.sm),
                ],
                const Divider(),
                const Text('Raqam, sales, udhar aur commission ki entries mein tabdeeli nahi hogi. Sirf is record ki tafseel cloud se replace hogi.'),
                const Text('Purani tabdeeli audit mein rahegi.'),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Accept')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await service.acceptCloudRecord(preview);
      if (!mounted) return;
      ref.invalidate(syncStatusProvider);
      showAppMessage(context, 'Cloud ka record mehfooz ho gaya.');
    } catch (_) {
      if (mounted) showAppMessage(context, 'Record resolve nahi hua. Pehle sync karein ya admin se check karwayein.', isError: true);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        await _load(reset: true);
      }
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
    'create_product' => 'Naya product',
    'edit_product' => 'Product ki tabdeeli',
    _ => type?.toString().replaceAll('_', ' ') ?? 'Sync record',
  };

  String? _value(Map<String, Object?> row, String key) {
    final value = row[key]?.toString().trim();
    return value == null || value.isEmpty ? null : value;
  }

  String? _amount(Map<String, Object?> row, String key, String label) {
    final amount = row[key];
    return amount is int ? 'Rs. ${Money.format(amount)} - $label' : null;
  }

  Widget _issueCard(Map<String, Object?> row) {
    final bill = _value(row, 'bill_number');
    final name = _value(row, 'customer_name') ?? _value(row, 'record_name');
    final expense = _value(row, 'expense_description');
    final operation = _operationLabel(row['operation_type']);
    final isConflict = row['status'] == 'conflict';
    final hasCloudBill = isConflict && row['cloud_bill_total'] is int;
    final canAcceptRecord = isConflict && row['last_error'] == 'VERSION_CONFLICT' &&
        const ['edit_expense','edit_customer','edit_painter','edit_worker','worker_status'].contains(row['operation_type']);
    final details = <String?>[
      if (bill != null) operation,
      if (name != null) 'Naam: $name',
      if (expense != null) 'Kharcha: $expense',
      _amount(row, 'record_amount', 'Is device ki raqam'),
      _amount(row, 'bill_total', 'Is device ka bill'),
      _amount(row, 'bill_discount', 'Discount'),
      _amount(row, 'bill_paid', 'Is device par wasooli'),
      _reason(row),
      if (hasCloudBill) ...[
        'Cloud se mili aakhri mehfooz bill ki tafseel:',
        _amount(row, 'cloud_bill_total', 'Cloud ka bill'),
        _amount(row, 'cloud_bill_discount', 'Cloud discount'),
        _amount(row, 'bill_difference', 'Local aur cloud bill ka farq'),
        'Local version: ${row['bill_version']} | Cloud version: ${row['cloud_bill_version']}',
        if (row['cloud_bill_status'] == 'cancelled') 'Cloud par bill cancel hai.',
        'Yeh cloud ka hold par rakha record hai. Asal wasooli ka hisaab check karna baqi hai.',
      ] else if (isConflict && bill != null)
        'Cloud ki raqam abhi available nahi. Admin se bill check karwayein.',
      shopDateTime(row['created_at']?.toString()),
    ].whereType<String>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              bill == null ? operation : 'Bill #$bill',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final detail in details)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(detail),
              ),
            if (bill == null && name == null && expense == null)
              Text('Ref: ${row['entity_id']}'),
            if (hasCloudBill &&
                row['operation_type'] == 'correct_bill' &&
                row['last_error'] == 'VERSION_CONFLICT' &&
                row['bill_total'] is int &&
                row['bill_paid'] == row['bill_total'] &&
                row['cloud_bill_status'] == 'confirmed')
              TextButton(
                onPressed: _loading ? null : () => _acceptCloud(row),
                child: const Text('Cloud ka hisaab sahi hai'),
              ),
            if (canAcceptRecord)
              TextButton(
                onPressed: _loading ? null : () => _acceptRecord(row),
                child: const Text('Cloud ka hisaab sahi hai'),
              ),
            if (isConflict)
              const Text('Agar asal hisaab match nahi karta to admin se check karwayein.'),
            if (!isConflict)
              TextButton(
                onPressed: _loading ? null : () => _retry(row),
                child: const Text('Dobara sync karein'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sync masail')),
    body: SafeArea(
      child: ListView.builder(
        padding: const EdgeInsets.all(AppSpacing.lg),
        itemCount: _rows.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) {
            return const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.md),
              child: Text(
                'Local data mehfooz hai. Conflict record ko delete ya overwrite na karein. Admin se rabta karein.',
              ),
            );
          }
          if (index == _rows.length + 1) {
            if (_loading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_error) {
              return TextButton(
                onPressed: () => _load(reset: true),
                child: const Text('Dobara koshish karein'),
              );
            }
            if (_rows.isEmpty) {
              return const Center(child: Text('Koi sync masla nahi.'));
            }
            return _more
                ? TextButton(
                    onPressed: _load,
                    child: const Text('Mazeed dekhein'),
                  )
                : TextButton(
                    onPressed: () => _load(reset: true),
                    child: const Text('Dobara load karein'),
                  );
          }
          final row = _rows[index - 1];
          return _issueCard(row);
        },
      ),
    ),
  );
}
